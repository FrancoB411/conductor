defmodule Conductor.Core.Stops do
  @moduledoc """
  The Rules that give a Card's Stop its Cause, and the changes to the Card's open Stop at each Clock Fact (conductor#53;
  docs/decisions/0026-record-stops-before-checks.md). The functions are pure: the StateKeeper builds the view of each
  Card, and writes the changes in the `stops` table.

  A Stop is one span of time in which a Card does not move, with one Cause. The Cause is one of a fixed list (`@causes`):
  a Stop with any other Cause cannot start. The first Rule that matches gives it:

  1. The Card is closed (Done, not open in the StateKeeper, or its issue closed in any column), and its session runs:
     `session-not-ended`. The Rule comes before the check of the hooks, so an Engineer with no hooks gets it too
     (conductor#171).
  2. A Card in Draft is not stopped: it waits for the Owner's move into Build.
  3. A Command of the Card failed, and Oban runs it again: `conductor-error`.
  4. The Card is in Review, and the code review of its newest commit still blocks after the last fix try:
     `owner-decision` (conductor#165).
  5. The Card is in Review, its CI is green, and nobody merged it within 10 minutes: `merge-not-run`.
  6. The Engineer works: not stopped.
  7. The Engineer has a dialog open, or ended its turn on a question or a menu of choices: `owner-decision`.
  8. The Card is in Build, the Engineer is idle, and the Card's branch has an open pull request that the Git host does
     not link to the Card: `pull-request-unlinked` (conductor#160). Its text names the pull request and the form that
     links it, `Closes #<n>`.
  9. The Engineer is idle, and CI runs: `ci-running`; CI is red: `ci-failed`.
  10. Nothing above matches: `no-reason`, a Delay.

  An Engineer with no state line (it started with no hooks) gives no Stop from Rule 6 on: Conductor cannot tell.
  """

  alias Conductor.Core.Facts.Engineer

  @causes ~w(owner-decision pull-request-unlinked ci-running ci-failed merge-not-run session-not-ended conductor-error no-reason)

  # shortcut: [sc-99b9e014] a fixed 10-minute Time budget of the merge; the upgrade path is conductor#94
  @merge_budget 600
  # The longest text that a Stop keeps, so a row stays small.
  @text_length 4000

  @working ~w(UserPromptSubmit PostToolUse)
  @asking ~w(Notification PreToolUse)
  @ci_red ~w(failure error)

  @typedoc """
  What the StateKeeper knows of one Card at a Clock Fact: its Stage (nil for a Card that the StateKeeper has no Facts
  of), whether its issue is closed, its CI result, the open pull request on its branch that the Git host does not link
  to it (the Card and the pull request's number, nil for none), the Engineer of its running session (nil for none),
  the time since its pull request is green in Review, whether Oban runs a failed Command of the Card again, and whether
  the code review of its newest commit spent its budget.
  """
  @type view :: %{
          required(:stage) => atom() | nil,
          required(:closed?) => boolean(),
          required(:ci) => String.t() | nil,
          optional(:unlinked) => %{card: String.t(), pull: pos_integer()} | nil,
          required(:engineer) => Engineer.t() | nil,
          required(:green_since) => DateTime.t() | nil,
          required(:conductor_error?) => boolean(),
          optional(:review_spent?) => boolean()
        }

  @typedoc "The open Stop of a Card: its Cause and its start."
  @type open :: %{
          required(:cause) => String.t(),
          required(:began_at) => DateTime.t(),
          optional(atom()) => term()
        }

  @typedoc "One change to the Stops of a Card: end the open Stop at a time, by someone or something; start a new one."
  @type change :: {:end, DateTime.t(), String.t()} | {:start, map()}

  @doc """
  The changes to the Stops of the Card of `view` at `now`, with `open` its open Stop or nil: none while the Cause and
  its start stay the same. A Stop ends at the time that its end is known (a prompt, or the Engineer's next turn end),
  else at `now`, and the next Stop starts at that same time.
  """
  @spec changes(open() | nil, view(), DateTime.t()) :: [change()]
  def changes(nil, view, now) do
    {cause, since} = cause(view, now)
    start(cause, since || now, view)
  end

  def changes(open, view, now) do
    {cause, since} = cause(view, now)

    cond do
      after?(since, open.began_at) ->
        [{:end, since, ended_by(open, cause, view)} | start(cause, since, view)]

      cause == open.cause ->
        []

      true ->
        [{:end, now, ended_by(open, cause, view)} | start(cause, now, view)]
    end
  end

  # The Cause of the Card of `view` at `now`, or nil when the Card moves, with the time that the state began when the
  # Card knows it, or nil.
  defp cause(%{stage: stage, closed?: closed?, engineer: %Engineer{}}, _now)
       when stage in [nil, :done] or closed?,
       do: {"session-not-ended", nil}

  defp cause(%{stage: stage}, _now) when stage not in [:build, :review], do: {nil, nil}
  defp cause(%{conductor_error?: true}, _now), do: {"conductor-error", nil}
  defp cause(%{stage: :review, review_spent?: true}, _now), do: {"owner-decision", nil}

  # shortcut: [sc-e7ba8d56] every pull request counts as reversible here, so an irreversible green pull request gets a
  # Time budget and not `owner-decision`; the upgrade path is conductor#94
  defp cause(%{stage: :review, ci: "success", green_since: %DateTime{} = green}, now) do
    over = DateTime.add(green, @merge_budget)
    if DateTime.compare(now, over) == :lt, do: {nil, nil}, else: {"merge-not-run", over}
  end

  defp cause(%{engineer: %Engineer{hook: nil}}, _now), do: {nil, nil}

  defp cause(%{engineer: %Engineer{hook: hook, at: at}}, _now) when hook in @working,
    do: {nil, at}

  defp cause(%{engineer: %Engineer{hook: hook, at: at}}, _now) when hook in @asking,
    do: {"owner-decision", at}

  defp cause(%{engineer: engineer} = view, _now),
    do: {idle(engineer, view), engineer && engineer.at}

  # The Cause of an idle Engineer, or of a Card with no session.
  defp idle(%Engineer{hook: "Stop", text: text}, view) when is_binary(text) and text != "" do
    if asks?(text), do: "owner-decision", else: idle(nil, view)
  end

  defp idle(_engineer, %{stage: :build, unlinked: %{}}), do: "pull-request-unlinked"
  defp idle(_engineer, %{ci: "pending"}), do: "ci-running"
  defp idle(_engineer, %{ci: ci}) when ci in @ci_red, do: "ci-failed"
  defp idle(_engineer, _view), do: "no-reason"

  # shortcut: [sc-ffc56b16] text heuristic for an Owner's decision, a report whose last paragraph lists `1)` items
  # counts as a menu; the upgrade path is conductor#94
  #
  # True when the last paragraph of `text` asks the Owner: a line of it ends with a question mark (markdown marks after
  # it count), or it offers a menu of two or more choices, `1)` or `A)`, as the Engineer of conductor#34 did.
  defp asks?(text) do
    last = text |> String.trim() |> String.split(~r/\n\s*\n/) |> List.last()

    Regex.match?(~r/\?[*_`)\s]*$/m, last) or
      length(Regex.scan(~r/(?:^|\s)(?:\d{1,2}|[A-Z])\)\s/, last)) >= 2
  end

  defp start(nil, _at, _view), do: []

  defp start(cause, at, %{engineer: engineer} = view) when cause in @causes,
    do: [
      {:start,
       %{
         cause: cause,
         began_at: at,
         engineer: engineer && engineer.session,
         text: text(cause, view),
         last_hook: engineer && engineer.hook
       }}
    ]

  # The text of a Stop: the form that links an unlinked pull request, else the Engineer's last message.
  defp text("pull-request-unlinked", %{unlinked: %{card: card, pull: pull}}) do
    [_repo, number] = String.split(card, "#", parts: 2)

    "Gitea does not link pull request ##{pull} to #{card}, so its merge would not close the Card. " <>
      "Write `Closes ##{number}` on the first line of its body."
  end

  defp text(_cause, %{engineer: engineer}),
    do: engineer && engineer.text && String.slice(engineer.text, 0, @text_length)

  # Who or what ended `open`: the sender of the prompt that started a turn; the Owner, who answered the dialog of an
  # asking Stop, after which a tool ran; the Engineer, which worked by itself and stopped again; the close of the Card
  # or the end of its session; or another Fact of the Card.
  defp ended_by(_open, nil, %{engineer: %Engineer{hook: "UserPromptSubmit", from: from}}),
    do: from

  defp ended_by(%{cause: "owner-decision"}, nil, %{engineer: %Engineer{hook: "PostToolUse"}}),
    do: "owner"

  defp ended_by(_open, nil, %{engineer: %Engineer{hook: "PostToolUse"}}), do: "engineer"

  defp ended_by(open, cause, %{stage: stage, closed?: closed?, engineer: engineer}) do
    cond do
      cause != nil and after?(time(engineer), open.began_at) -> "engineer"
      stage in [nil, :done] or closed? -> closed_by(open)
      true -> "card-changed"
    end
  end

  defp closed_by(%{cause: "session-not-ended"}), do: "session-ended"
  defp closed_by(_open), do: "card-closed"

  defp time(%Engineer{at: at}), do: at
  defp time(nil), do: nil

  defp after?(%DateTime{} = time, began_at), do: DateTime.compare(time, began_at) == :gt
  defp after?(nil, _began_at), do: false
end
