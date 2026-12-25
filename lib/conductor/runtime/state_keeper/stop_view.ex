defmodule Conductor.Runtime.StateKeeper.StopView do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that reads what the Stops need, and gives no write of the `stops` table
  (conductor#53, conductor#222). Only the StopRecorder calls it.

  - `known/3`: at a Clock Fact, the open Stops, the Cards whose failed Command Oban runs again or stopped, the Command
    in flight of each Card and the end of its newest ended Stop (conductor#492), and the done Commands of each Card
    (`StateKeeper.StopTable.done/0`, conductor#545).
  - `of/2`: the view of one Card that `Conductor.Core.Stops` takes, from what the StateKeeper knows. It holds the
    refusal of the AI Coding Tool's guard that the Card's Engineer is stuck on, when a line of the Card names its call
    (`Conductor.Core.Refusals.named/2`, conductor#512).

  It keeps no Command in memory: the job queue holds each done Command, so a restart gives the same view
  (conductor#545). It reads the result of each done job through `Conductor.Core.CommandResults`, the one reader of a
  done result.

  A read that fails gives `:error`; the helper of the table logs it, and the next Clock Fact tries again.
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.CommandResults
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.FailedCommands
  alias Conductor.Core.Refusals
  alias Conductor.Core.Stops
  alias Conductor.Core.Work
  alias Conductor.Runtime.StateKeeper.StopTable

  # The Commands that start a session of the Card's Engineer (conductor#533). Each one supersedes a failed Command of
  # the session before it (`StopTable.failed_cards/1`, conductor#649).
  @starts ~w(start_engineer restart_engineer)

  # The columns where an Engineer works, from the one column list of the CommandPicker (conductor#587).
  @live CommandPicker.columns(:build, :review)

  @typedoc "What the StateKeeper knows at a Clock Fact, for the view of each Card."
  @type known :: %{
          cards: map(),
          engineers: map(),
          engineers_at: DateTime.t() | nil,
          green: map(),
          merge_budget: pos_integer() | :unknown,
          unreported: %{binary() => binary()},
          no_ci_started_after: pos_integer(),
          errors: %{binary() => FailedCommands.t()},
          acting: %{binary() => %{command: binary(), since: DateTime.t()}},
          ended: %{binary() => DateTime.t()},
          waiting: [binary()] | :unknown,
          queued: %{binary() => non_neg_integer()},
          places: %{binary() => non_neg_integer()},
          dying: [binary()],
          started: %{binary() => DateTime.t()},
          done: %{binary() => done()},
          acted: %{binary() => acted()}
        }

  @typedoc """
  The results of Conductor's own Commands of one Card, from its done jobs (conductor#491, conductor#545): the head that
  Conductor merged, and the time that a `stop_engineer` asked the Card's session to end, until a later start of a
  session; nil for an ask before the first Clock Fact.
  """
  @type done :: %{
          optional(:merged) => binary(),
          optional(:ending) => DateTime.t() | nil
        }

  @typedoc """
  The newest done Command that moves a Card (`StateKeeper.StopTable.done/0`, conductor#496): its name and the time that
  Oban completed its job.
  """
  @type acted :: %{command: binary(), at: DateTime.t()}

  @doc """
  The open Stops by Card, and what the StateKeeper knows at a Clock Fact. It takes its Cards `cards`, the Engineers by
  Card `engineers`, and these `times`:

  - `green`: the time since each Card in Review has its pull request green.
  - `unreported`: the newest commit of each Card whose walk stops at a required check with no status (conductor#122).
  - `no_ci_started_after`: the seconds after which such a check names itself on the Card's Stop (conductor#673).
  - `merge_budget`: the merge budget from the newest merges that Gitea holds (conductor#94, conductor#537). `:unknown`
    before the first today `MeasureInputs` Fact.
  - `waiting`: the Cards that the newest Build queue holds (conductor#359). `:unknown` before the first one
    (conductor#491).
  - `queued` and `places`: the count of the Cards ahead of each Card in the merge queue of its repo (conductor#548),
    and in the build queue (conductor#575).
  - `engineers_at`: the time of the Clock Fact before the newest `Engineers` Fact, nil before the first one.

  It reads the Command in flight of each Card and the end of its newest ended Stop (`StateKeeper.StopTable`,
  conductor#492). It reads the done Commands of each Card from the job queue (`StopTable.done/0`, conductor#545): the
  newest Command that moves the Card (`acted`), the time that Conductor queued the start of the Card's Engineer when
  that start is the Card's newest Command (conductor#533), and the results of the merge and of the ask to end the
  session (`done`).
  """
  @spec known(map(), map(), %{
          required(:green) => map(),
          required(:unreported) => %{binary() => binary()},
          required(:no_ci_started_after) => pos_integer(),
          required(:merge_budget) => pos_integer() | :unknown,
          required(:waiting) => [binary()] | :unknown,
          optional(atom()) => term()
        }) ::
          {:ok, %{binary() => StopTable.stop()}, known()} | :error
  def known(cards, engineers, times) do
    with {:ok, open} <- StopTable.open(),
         {:ok, errors} <- StopTable.failed_cards(@starts),
         {:ok, acting} <- StopTable.acting(),
         {:ok, done} <- StopTable.done(),
         {:ok, ended} <- StopTable.ended() do
      read = %{errors: errors, acting: acting, ended: ended}
      {:ok, open, known_of(cards, engineers, times, Map.merge(read, of_jobs(done)))}
    end
  end

  @doc """
  What the done jobs `jobs` (`StateKeeper.StopTable.done/0`), the oldest completion first, tell the Stops of each Card
  (conductor#545):

  - `acted`: its newest done Command with a time, and the time of its run (conductor#496). A run before the first
    Clock Fact has no time, so it is no newest Command.
  - `started`: the time that Conductor queued the start of its Engineer, when that start is its newest done Command
    (conductor#533). Take a later Command, such as the move into Build after the Card went back to Draft: the Card then
    waits on that Command.
  - `done`: the results of its Commands (`Conductor.Core.CommandResults.of/1`): the head of its newest merge, and the
    time of the ask to end its session, until a later start of a session. A job of an older release keeps no result
    text; Oban completed it, so it counts as done.
  """
  @spec of_jobs([StopTable.done()]) :: %{
          acted: %{binary() => acted()},
          started: %{binary() => DateTime.t()},
          done: %{binary() => done()}
        }
  def of_jobs(jobs) do
    newest = Map.new(jobs, &{&1.card, &1})

    %{
      acted:
        for(
          %{at: %DateTime{} = at} = job <- jobs,
          into: %{},
          do: {job.card, %{command: job.command, at: at}}
        ),
      started:
        for(
          {card, %{command: command} = job} <- newest,
          command in @starts,
          into: %{},
          do: {card, job.queued}
        ),
      done: for(job <- jobs, reduce: %{}, do: (done -> put_results(job, done)))
    }
  end

  # Keeps the results of the done job `job` in `done`, by Card.
  defp put_results(%{card: card} = job, done) do
    run = %{
      card: card,
      command: job.command,
      result: job.result || "done",
      args: %{"head" => job.head}
    }

    kept =
      for result <- CommandResults.of(run),
          reduce: Map.get(done, card, %{}),
          do: (kept -> keep(kept, result, job.at))

    case kept do
      none when none == %{} -> Map.delete(done, card)
      kept -> Map.put(done, card, kept)
    end
  end

  defp keep(kept, {:merged, head}, _at), do: Map.put(kept, :merged, head)
  defp keep(kept, :ending, at), do: Map.put(kept, :ending, at)
  defp keep(kept, :started, _at), do: Map.delete(kept, :ending)
  defp keep(kept, _column, _at), do: kept

  # What the StateKeeper knows: its Cards and Engineers, the times of the StopRecorder, and the reads of the tables.
  defp known_of(cards, engineers, times, read),
    do:
      Map.merge(read, %{
        cards: cards,
        engineers: engineers,
        engineers_at: Map.get(times, :engineers_at),
        booted_at: Map.get(times, :booted_at),
        green: times.green,
        unreported: times.unreported,
        no_ci_started_after: times.no_ci_started_after,
        merge_budget: times.merge_budget,
        waiting: times.waiting,
        queued: Map.get(times, :queued, %{}),
        places: Map.get(times, :places, %{}),
        dying: Map.get(times, :dying, [])
      })

  @doc """
  What the StateKeeper knows of `card` (`Conductor.Core.Stops.view/0`), from `known`. A Fact that the StateKeeper did
  not read yet is `:unknown` (conductor#491): `waiting?` before the first Build queue, `unreported` while the
  required checks name an older commit than the head of the Card's pull request. `queued` is nil for a Card that the
  newest merge queue does not hold, and 0 for the head of an order (conductor#600). The Card is `unread?` while its newest read
  (`read_at`) is older than its newest write: the Engineer's newest hook, or the Card's newest done Command
  (conductor#600). The view also holds the Card's newest done Command that moves it (`acted`), from which the Rules
  time a Card that waits on Conductor's next Command (conductor#496). Its `started` runs from the start of the Card's Engineer, moved later by the time that the API
  refused the Engineer's hooks before the Card's first full read since Conductor's start (conductor#649). It holds the Check that stops the Card's walk and its result (`stopped_at`), from which the Rules read why the Card waits
  (conductor#531).
  """
  @spec of(binary(), known()) :: map()
  def of(card, known) do
    facts = get_in(known.cards, [card, :facts])
    pull_request = facts[:pull_request]

    %{
      stage: get_in(known.cards, [card, :walk, :stage]),
      over: Work.over(facts, get_in(known.cards, [card, :walk])),
      ci: pull_request && pull_request.ci,
      pull: pull_request && pull_request.number,
      pushed_at: pushed_at(pull_request),
      unlinked: unlinked(card, pull_request),
      engineer: known.engineers[card],
      green_since: known.green[card],
      irreversible?: irreversible?(facts),
      label_off: label_off(card, facts),
      merge_budget: known.merge_budget,
      conductor_error: failed_text(current(known.errors[card], pull_request)),
      stopped_at: stopped_at(known.cards[card]),
      spec: spec(facts),
      refused: refused(known.engineers[card], facts[:card]),
      acting: known.acting[card],
      ended_at: known.ended[card],
      blockers: blockers(facts),
      # The Engineer's open question on the Card (conductor#650).
      question: question(facts[:comments]),
      # The Owner step that each failed job of the red newest commit names (conductor#674).
      owner_step: pull_request && pull_request.owner_step
    }
    |> Map.merge(known_facts(card, known, pull_request))
  end

  # The Git host's time of the newest push to the open pull request, which ends a wait on the CI of an older push
  # (conductor#747); nil for no pull request, or a merged or closed one.
  defp pushed_at(%{pushed_at: at}) when is_integer(at), do: DateTime.from_unix!(at)
  defp pushed_at(_pull_request), do: nil

  # True while the Card's newest read, `read_at`, is older than its newest write (conductor#600): the Engineer's newest
  # hook, or the Card's newest done Command, such as a push, the end of a code review or a merge. Each Fact of the Card
  # may be old then. A read at the time of the write counts.
  defp unread?(entry, engineer, acted),
    do: written?(entry, hook_at(engineer)) or written?(entry, done_at(acted))

  defp written?(_entry, nil), do: false
  defp written?(entry, at), do: not read_since?(entry, at)

  defp hook_at(%{at: %DateTime{} = at}), do: at
  defp hook_at(_engineer), do: nil

  defp done_at(%{at: %DateTime{} = at}), do: at
  defp done_at(_acted), do: nil

  defp read_since?(%{read_at: %DateTime{} = read_at}, at), do: not DateTime.before?(read_at, at)
  defp read_since?(_entry, _at), do: false

  # The Facts of the view that can be unknown, and those that Conductor's own Commands give (conductor#491).
  defp known_facts(card, known, pull_request) do
    done = Map.get(Map.get(known, :done, %{}), card, %{})
    entry = known.cards[card] || %{}
    acted = Map.get(known, :acted, %{})[card]

    %{
      unreported: unreported(entry, known.unreported[card], known.no_ci_started_after),
      waiting?: waiting?(card, known.waiting),
      place: Map.get(known, :places, %{})[card],
      dying?: card in Map.get(known, :dying, []),
      queued: Map.get(known, :queued, %{})[card],
      merged?: merged?(pull_request, done[:merged]),
      ending?:
        ending?(Map.fetch(done, :ending), known.engineers[card], Map.get(known, :engineers_at)),
      acted: acted,
      started:
        started(known.started[card], Map.get(entry, :known_at), Map.get(known, :booted_at)),
      unread?: unread?(entry, known.engineers[card], acted)
    }
  end

  # True when a `stop_engineer` asked the Card's session to end at `asked`, and an `Engineers` Fact after the ask still
  # finds the session (conductor#491): then the session did not end. A Fact at the time of the ask may come before it.
  # An ask before the first Clock Fact has no time: each Engineers Fact with a time comes after it.
  defp ending?({:ok, nil}, %{} = _engineer, %DateTime{}), do: true

  defp ending?({:ok, %DateTime{} = asked}, %{} = _engineer, %DateTime{} = seen),
    do: DateTime.after?(seen, asked)

  defp ending?(_asked, _engineer, _seen), do: false

  defp waiting?(_card, :unknown), do: :unknown
  defp waiting?(card, waiting), do: card in waiting

  # True when the Card's pull request is merged: the GitHost Sensor read it, or Conductor merged its head
  # (conductor#491).
  defp merged?(%{merged: true}, _head), do: true
  defp merged?(_pull_request, nil), do: false
  defp merged?(%{head: head}, merged), do: head == merged
  defp merged?(nil, _merged), do: true

  # True when the Card has or ever had the label that marks it irreversible (conductor#759), and the Owner has not
  # granted its merge: it waits on the Owner (conductor#94). After the grant, Conductor merges it as a reversible Card
  # (conductor#652).
  defp irreversible?(%{approved: %{merge: true}}), do: false
  defp irreversible?(facts), do: facts[:irreversible] == true

  # The Card, when it is `irreversible?` and the label went off it (conductor#759); else nil.
  defp label_off(card, %{card: %Card{labels: labels}} = facts),
    do: if(irreversible?(facts) and not Card.irreversible?(labels), do: card)

  defp label_off(_card, _facts), do: nil

  # The time from which the start budget of the Card's Engineer runs (conductor#533): the start that Conductor queued,
  # moved later by the time that the API refused the Engineer's hooks (conductor#649). The API refuses them from the
  # later of this copy's first Clock Fact (`booted_at`) and the start, until the Card's first full read since then
  # (`known_at`). So a restart keeps the end of the budget when the Sensors read the Card at once.
  defp started(nil, _known_at, _booted_at), do: nil

  defp started(at, %DateTime{} = known_at, %DateTime{} = booted_at) do
    refused = DateTime.diff(known_at, later(booted_at, at))
    if refused > 0, do: DateTime.add(at, refused), else: at
  end

  defp started(at, _known_at, _booted_at), do: at

  defp later(one, other), do: if(DateTime.after?(one, other), do: one, else: other)

  # The failed Command of a Card, or nil when the Engineer pushed a commit after its last try (conductor#649): the push
  # is newer work of the Card, so the old failure is no longer its state. A push and a try in the same second count
  # as the failure.
  defp current(%{at: %DateTime{} = at} = failed, %{pushed_at: pushed_at})
       when is_integer(pushed_at) do
    if pushed_at > DateTime.to_unix(at), do: nil, else: failed
  end

  defp current(failed, _pull_request), do: failed

  # The text of the failed Command of a Card that Oban runs again or stopped, for its `conductor-error` Stop
  # (conductor#284, conductor#309).
  defp failed_text(nil), do: nil
  defp failed_text(failed), do: FailedCommands.text(failed)

  # The open blockers of a Card that the Owner moved into Build or Review (conductor#122).
  defp blockers(%{column: column, blockers: blockers}) when column in @live,
    do: blockers

  defp blockers(_facts), do: []

  # The text of the Engineer's open question that the Comments Fact holds (conductor#650); nil for none.
  defp question(%{question: question}), do: question
  defp question(_comments), do: nil

  # The required checks with no status on `commit`, and the time that "No CI started after" passes for it
  # (conductor#122). `commit` is the newest commit of a Card whose walk stops at RequiredChecksReported
  # (`Conductor.Core.Stops.unreported_head/1`). The time is the wait `wait`, in seconds, after the later of the Git
  # host's time of the newest push, `pushed_at` (conductor#533), and the newest end of a required check
  # (`Stops.unreported/3`, conductor#673). So a restart keeps the end of the wait. nil when each one reported, while a
  # required check runs, or with no push time. The required checks of a Card in Build can name an older commit than
  # its pull request's head. They are then unknown: the StateKeeper did not read the checks of the head yet
  # (conductor#491).
  defp unreported(
         %{
           walk: %{stage: :build},
           facts: %{
             required_checks: %{commit: commit},
             pull_request: %{head: head, merged: false}
           }
         },
         nil,
         _wait
       )
       when is_binary(head) and commit != head,
       do: :unknown

  defp unreported(
         %{facts: %{required_checks: checks, pull_request: %{pushed_at: pushed_at}}},
         commit,
         wait
       )
       when is_binary(commit) and is_integer(pushed_at),
       do: Stops.unreported(%{checks | commit: commit}, pushed_at, wait)

  defp unreported(_entry, _commit, _wait), do: nil

  # The rules that the text of a Card in Build or Review breaks (conductor#199): a Card in Draft waits for the Owner's
  # move, and a Card in Done is closed.
  defp spec(%{column: column, spec: spec}) when column in @live, do: spec
  defp spec(_facts), do: []

  # The refusal of the guard that the Card's Engineer is stuck on, with the line of the Card that names its call; nil
  # when the Engineer is not stuck, or no line names the call (conductor#512).
  defp refused(%{refused: %{} = refusal}, %Card{body: body}), do: Refusals.named(refusal, body)

  defp refused(_engineer, _card), do: nil

  # The Check that stops the Card's walk and its result, from the Card's saved results (conductor#531); nil for a walk
  # that no Check stops, or a Card that the StateKeeper holds no walk of.
  defp stopped_at(%{walk: %{check: check}} = entry),
    do: {check, get_in(entry, [:results, check, :result])}

  defp stopped_at(_entry), do: nil

  # The open pull request on the Card's branch that the Git host does not link to the Card, or nil (conductor#160).
  defp unlinked(card, %{unlinked: pull}) when is_integer(pull), do: %{card: card, pull: pull}
  defp unlinked(_card, _pull_request), do: nil
end
