defmodule Conductor.Commands.FreshStart do
  @moduledoc """
  Gives the Engineer of a Card a Fresh Start (conductor#33; guides/architecture/card-lifecycle.md, "The Fresh Start"). The
  CommandPicker picks it when CI fails on a second commit of the Card's pull request. The AI Session Adapter clears the
  Engineer's session and gives it its first prompt again, so the Engineer reads AGENTS.md and the Card with a fresh
  mind, and goes on from its own branch. The prompt of red CI follows the first prompt (conductor#274): the Command
  reads the red commit from its fingerprint and each failed check of that commit from the GitHost, so the Engineer
  fixes the failed checks and never starts again from the Card alone.

  The CommandPicker also picks it when Conductor's code review fails the newest commit (conductor#165): then it names
  the reviewed commit (`:review`), and the first prompt goes with the prompt of a failed review, which names the review
  comment, so the Engineer fixes from the Card, the guides and the review together.

  A request to run a Check again keys it once more (`again`, conductor#473): a failed review that answered a request to
  run `CodeReviewPassed` again, and the Fresh Start that replaces the tell of red CI. The Command takes the time off the
  fingerprint before it reads the red commit.

  It never stops a turn (conductor#274). While the Engineer works on a turn, or waits on a dialog, the Command waits
  30 seconds and asks again (Oban's snooze), as NotifyEngineer does (conductor#57).

  It asks the Authorizer first; only the system Scope and the Owner may give an Engineer a Fresh Start. With no Engineer
  running on the Card, it fails, and ObanUniqueJob tries it again: a Fresh Start that did not happen is never done.

  **Bound:** one job for each red commit after the first and for each failed review. A waiting job asks once each
  30 seconds, until its Engineer ends a turn or ends; ObanUniqueJob keeps one job for each fingerprint.

  It reads the Card, so the first prompt lists each line of its `### Enforced Rules` as a task (conductor#260), and
  holds the Feature of the Card's Epic (`StartEngineer.epic/3`, conductor#201).
  """

  use Conductor.Command,
    name: :fresh_start,
    moves_card: true,
    params: [card: "card", fingerprint: "fingerprint"],
    optional: [review: "review"],
    input: [:review]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Commands.StartEngineer
  alias Conductor.Core.CardSpec
  alias Conductor.Scope
  alias Conductor.Turns

  # The seconds between two asks while the Engineer works on a turn, as NotifyEngineer waits (conductor#57).
  @wait 30

  # The fingerprint of the Fresh Start of red CI is `<card>:fresh-start:<commit>`, with the newest red commit.
  @ci_red ":fresh-start:"
  # The mark of a request to run a Check again in a fingerprint (`Conductor.Core.Fingerprinter.again/2`).
  @again ":again-"

  @doc """
  Clears the session of the Engineer of `card` and gives it its first prompt again, when `scope` may do it, with the
  prompt of red CI when the fingerprint names a red commit, or the prompt of the failed review of `review` when the
  params name one. It gives `{:snooze, seconds}` while the Engineer works on a turn.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          optional(:fingerprint) => String.t(),
          optional(:review) => String.t()
        }) :: :ok | {:snooze, pos_integer()} | {:error, term()}
  def run(%Scope{} = scope, %{card: card} = params) do
    with :ok <- Authorizer.authorize(scope, :fresh_start, card),
         true <- AISession.running?(card) || {:error, :not_running} do
      if Turns.between?(card),
        do: fresh_start(scope, card, params),
        else: {:snooze, @wait}
    end
  end

  defp fresh_start(scope, card, params) do
    with {:ok, reason} <- reason(card, params),
         {:ok, %{body: body} = text} <- GitHost.card(card),
         do:
           AISession.fresh_start(
             card,
             reason,
             CardSpec.enforced_rules(body),
             StartEngineer.epic(scope, card, text.milestone)
           )
  end

  # The reason of the Fresh Start, whose prompt follows the first prompt. A job of an older form names no red commit.
  defp reason(_card, %{review: commit}), do: {:ok, {:review, commit}}

  defp reason(card, params) do
    case String.split(params[:fingerprint] || "", @ci_red, parts: 2) do
      [_card, keyed] ->
        commit = plain(keyed)

        with {:ok, checks} <- GitHost.failed_checks(card, commit),
             do: {:ok, {:ci_red, commit, checks}}

      _older_form ->
        {:ok, nil}
    end
  end

  # The red commit with no time of a request to run a Check again: a request keys the Fresh Start once more
  # (conductor#473) by `:again-<time>` after the commit. A job holds its optional params all or none, so the time is
  # no param of its own.
  defp plain(keyed), do: keyed |> String.split(@again, parts: 2) |> hd()
end
