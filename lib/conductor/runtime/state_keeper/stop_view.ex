defmodule Conductor.Runtime.StateKeeper.StopView do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that reads what the Stops need, and gives no write of the `stops` table
  (conductor#53, conductor#222). Only the StopRecorder calls it.

  - `known/3`: at a Clock Fact, the open Stops, the Cards whose failed Command Oban runs again or stopped, and the
    Command in flight of each Card and the end of its newest ended Stop (conductor#492).
  - `of/2`: the view of one Card that `Conductor.Core.Stops` takes, from what the StateKeeper knows. It holds the
    refusal of the AI Coding Tool's guard that the Card's Engineer is stuck on, when a line of the Card names its call
    (`Conductor.Core.Refusals.named/2`, conductor#512).
  - `to_do/4` and `put_read/2`: the to-do list of a Role (`Conductor.Core.ToDo`), with the reads of each pull Sensor.
  - `keep_done/3`, `seen_running/2` and `still_done/3`: the results of Conductor's own Commands that no Sensor read
    yet (conductor#491).
  - `keep_acted/3` and `still_acted/2`: the newest Command that moves each open Card (conductor#496).

  A read that fails gives `:error`; the helper of the table logs it, and the next Clock Fact tries again.
  """

  alias Conductor.Core.CommandResults
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.FailedCommands
  alias Conductor.Core.Refusals
  alias Conductor.Core.ToDo
  alias Conductor.Core.Work
  alias Conductor.Runtime.StateKeeper.StopTable

  # The Commands that start a session of the Card's Engineer (conductor#533).
  @starts ~w(start_engineer restart_engineer)

  @typedoc "What the StateKeeper knows at a Clock Fact, for the view of each Card."
  @type known :: %{
          cards: map(),
          engineers: map(),
          green: map(),
          merge_budget: pos_integer() | :unknown,
          unreported: %{binary() => binary()},
          errors: %{binary() => FailedCommands.t()},
          acting: %{binary() => %{command: binary(), since: DateTime.t()}},
          ended: %{binary() => DateTime.t()},
          waiting: [binary()] | :unknown,
          queued: %{binary() => non_neg_integer()},
          places: %{binary() => non_neg_integer()},
          started: %{binary() => DateTime.t()},
          done: %{binary() => done()},
          acted: %{binary() => acted()},
          known_from: DateTime.t() | nil
        }

  @typedoc """
  The results of Conductor's own Commands of one Card that no Sensor read yet (conductor#491): the head that Conductor
  merged, and the ask of `stop_engineer` to end the Card's session: `:asked`, then `true` once an `Engineers` Fact
  after the ask still finds the session.
  """
  @type done :: %{
          optional(:merged) => binary(),
          optional(:ending) => :asked | true
        }

  @typedoc """
  The newest run of a Command that moves a Card (`StateKeeper.StopTable.acting_run?/2`, conductor#496): its name,
  the time of the Clock Fact before it, and whether it is done.
  """
  @type acted :: %{command: binary(), at: DateTime.t(), done?: boolean()}

  @typedoc "The `Column` Fact that a move or a put in Draft gives (`Conductor.Core.CommandResults`)."
  @type column :: CommandResults.result()

  @doc """
  Keeps the result of `action`, one run of a Command at `at`, in `done`, the results of Conductor's own Commands by
  Card (`Conductor.Core.CommandResults`, conductor#491): the head of a merge, the ask to end the session, which a new
  session ends. Gives `done` and each `Column` Fact of the run, for the StateKeeper to put.
  """
  @spec keep_done(%{binary() => done()}, CommandResults.run(), DateTime.t() | nil) ::
          {%{binary() => done()}, [column()]}
  def keep_done(done, %{card: card} = action, at) do
    results = CommandResults.of(action)

    kept =
      for result <- results,
          reduce: Map.get(done, card, %{}),
          do: (kept -> keep(kept, result, at))

    done = if kept == %{}, do: Map.delete(done, card), else: Map.put(done, card, kept)
    {done, for(%{column: _column} = column <- results, do: column)}
  end

  defp keep(kept, {:merged, head}, _at), do: Map.put(kept, :merged, head)
  defp keep(kept, :ending, _at), do: Map.put(kept, :ending, :asked)
  defp keep(kept, :started, _at), do: Map.delete(kept, :ending)
  defp keep(kept, _column, _at), do: kept

  @doc """
  Marks each ask to end a session in `done` that the `Engineers` Fact `engineers` still finds running, after the ask
  (conductor#491): then the session did not end, and the Stops give `session-not-ended`. An ask whose session the
  Fact does not find is done.
  """
  @spec seen_running(%{binary() => done()}, list()) :: %{binary() => done()}
  def seen_running(done, engineers) do
    running = for engineer <- engineers, do: engineer.card

    for {card, kept} <- done,
        kept = seen(kept, card in running),
        kept != %{},
        into: %{},
        do: {card, kept}
  end

  defp seen(%{ending: _ending} = kept, true), do: Map.put(kept, :ending, true)
  defp seen(kept, false), do: Map.delete(kept, :ending)
  defp seen(kept, _running?), do: kept

  @doc """
  The results of `done` that still say something that no Sensor read (conductor#491): a merge while the walk of its
  Card in `cards` stays in Review, and an ask to end a session while an Engineer of `engineers` runs on its Card. So
  `done` holds only the Cards on which a Sensor did not catch up yet.
  """
  @spec still_done(%{binary() => done()}, map(), map()) :: %{binary() => done()}
  def still_done(done, cards, engineers) do
    for {card, kept} <- done,
        kept = Map.reject(kept, &read?(&1, get_in(cards, [card, :walk]), engineers[card])),
        kept != %{},
        into: %{},
        do: {card, kept}
  end

  defp read?({:merged, _head}, walk, _engineer), do: not match?(%{stage: :review}, walk)
  defp read?({:ending, _ending}, _walk, engineer), do: engineer == nil

  @doc """
  Keeps `action`, one run of a Command at `at`, as the newest Command of its Card in `acted` (conductor#496), when the
  Command moves a Card (`StateKeeper.StopTable.acting_run?/2`), whatever its result. A run before the first Clock
  Fact has no time, so it keeps nothing.
  """
  @spec keep_acted(%{binary() => acted()}, CommandResults.run(), DateTime.t() | nil) ::
          %{binary() => acted()}
  def keep_acted(
        acted,
        %{card: card, command: command, result: result} = action,
        %DateTime{} = at
      ) do
    if StopTable.acting_run?(command, Map.get(action, :args, %{})),
      do: Map.put(acted, card, %{command: command, at: at, done?: done?(result)}),
      else: acted
  end

  def keep_acted(acted, _action, nil), do: acted

  defp done?("done" <> _what), do: true
  defp done?(_result), do: false

  @doc """
  The newest Commands of `acted` whose Card's work goes on in `cards`, the StateKeeper's Cards
  (`Conductor.Core.Work.over/2`): a Card whose work is over, or that the StateKeeper does not hold, waits on no
  Command. So `acted` holds at most one entry for each open Card.
  """
  @spec still_acted(%{binary() => acted()}, map()) :: %{binary() => acted()}
  def still_acted(acted, cards),
    do:
      Map.filter(acted, fn {card, _acted} ->
        Work.over(get_in(cards, [card, :facts]), get_in(cards, [card, :walk])) == nil
      end)

  @typedoc "The Role of a to-do list."
  @type role :: ToDo.role()

  @typedoc "One item of a to-do list."
  @type item :: ToDo.item() | ToDo.deploy_item() | ToDo.sensor_item()

  @typedoc "The last result and the failed reads in a row of each pull Sensor, for the Owner's list (conductor#205)."
  @type sensor_reads :: ToDo.sensor_reads()

  @doc "Puts the result of one read of a pull Sensor into `reads` (`Conductor.Core.ToDo.put_read/2`, conductor#205)."
  @spec put_read(sensor_reads(), %{sensor: atom(), result: atom()}) :: sensor_reads()
  defdelegate put_read(reads, read), to: ToDo

  @doc """
  The open Stops by Card, and what the StateKeeper knows at a Clock Fact. It takes its Cards `cards`, the Engineers by
  Card `engineers`, and these `times`:

  - `green`: the time since each Card in Review has its pull request green.
  - `unreported`: the newest commit of each Card whose walk stops at a required check with no status (conductor#122).
  - `merge_budget`: the merge budget from the newest merges that Gitea holds (conductor#94, conductor#537). `:unknown`
    before the first today `MeasureInputs` Fact.
  - `waiting`: the Cards that the newest Build queue holds (conductor#359). `:unknown` before the first one
    (conductor#491).
  - `queued` and `places`: the count of the Cards ahead of each Card in the merge queue of its repo (conductor#548),
    and in the build queue (conductor#575).
  - `done`: the results of Conductor's own Commands by Card (conductor#491).
  - `acted`: the newest Command that moves each Card (conductor#496).
  - `known_from`: the time of the StateKeeper's first Clock Fact (conductor#496).

  It reads the Command in flight of each Card and the end of its newest ended Stop (`StateKeeper.StopTable`,
  conductor#492). It also reads the time that Conductor queued the start of each Card's Engineer
  (`StopTable.newest_done/0`, conductor#533). It keeps that time only when the start is the Card's newest completed
  Command that moves it.
  """
  @spec known(map(), map(), %{
          green: map(),
          unreported: %{binary() => binary()},
          merge_budget: pos_integer() | :unknown,
          waiting: [binary()] | :unknown,
          done: %{binary() => done()},
          acted: %{binary() => acted()},
          known_from: DateTime.t() | nil
        }) ::
          {:ok, %{binary() => StopTable.stop()}, known()} | :error
  def known(cards, engineers, times) do
    with {:ok, open} <- StopTable.open(),
         {:ok, errors} <- StopTable.failed_cards(),
         {:ok, acting} <- StopTable.acting(),
         {:ok, newest} <- StopTable.newest_done(),
         {:ok, ended} <- StopTable.ended() do
      read = %{errors: errors, acting: acting, started: started(newest), ended: ended}
      {:ok, open, known_of(cards, engineers, times, read)}
    end
  end

  # The time that Conductor queued the start of each Card's Engineer (conductor#533). It holds a Card only when its
  # newest completed Command that moves it starts the Engineer. Take a later Command, such as the move into Build after
  # the Card went back to Draft. The Card then waits on that Command, as `keep_acted/3` keeps only the newest one.
  defp started(newest),
    do: for({card, {command, at}} <- newest, command in @starts, into: %{}, do: {card, at})

  # What the StateKeeper knows: its Cards and Engineers, the times of the StopRecorder, and the reads of the tables.
  defp known_of(cards, engineers, times, read),
    do:
      Map.merge(read, %{
        cards: cards,
        engineers: engineers,
        green: times.green,
        unreported: times.unreported,
        merge_budget: times.merge_budget,
        waiting: times.waiting,
        queued: Map.get(times, :queued, %{}),
        places: Map.get(times, :places, %{}),
        done: times.done,
        acted: times.acted,
        known_from: times.known_from
      })

  @doc """
  What the StateKeeper knows of `card` (`Conductor.Core.Stops.view/0`), from `known`. A Fact that the StateKeeper did
  not read yet is `:unknown` (conductor#491): `waiting?` before the first Build queue, `unreported` while the
  required checks name an older commit than the head of the Card's pull request. `queued` is nil for a Card that the
  newest merge queue does not hold, and 0 for the head of an order (conductor#600). The Card is `unread?` while its newest read
  (`read_at`) is older than its newest write: the Engineer's newest hook, or the Card's newest done Command
  (conductor#600). The view also holds the Card's newest Command that moves it (`acted`) and the StateKeeper's first
  Clock Fact (`known_from`), from which the Rules time a Card that waits on Conductor's next Command (conductor#496). It
  holds the Check that stops the Card's walk and its result (`stopped_at`), from which the Rules read why the Card waits
  (conductor#531).
  """
  @spec of(binary(), known()) :: map()
  def of(card, known) do
    pull_request = get_in(known.cards, [card, :facts, :pull_request])

    %{
      stage: get_in(known.cards, [card, :walk, :stage]),
      over: Work.over(get_in(known.cards, [card, :facts]), get_in(known.cards, [card, :walk])),
      ci: pull_request && pull_request.ci,
      pull: pull_request && pull_request.number,
      unlinked: unlinked(card, pull_request),
      engineer: known.engineers[card],
      green_since: known.green[card],
      irreversible?: irreversible?(get_in(known.cards, [card, :facts, :card])),
      merge_budget: known.merge_budget,
      conductor_error: failed_text(known.errors[card]),
      stopped_at: stopped_at(known.cards[card]),
      spec: spec(get_in(known.cards, [card, :facts])),
      refused: refused(known.engineers[card], get_in(known.cards, [card, :facts, :card])),
      acting: known.acting[card],
      ended_at: known.ended[card],
      blockers: blockers(get_in(known.cards, [card, :facts])),
      started: known.started[card]
    }
    |> Map.merge(known_facts(card, known, pull_request))
  end

  # True while the Card's newest read, `read_at`, is older than its newest write (conductor#600): the Engineer's newest
  # hook, or the Card's newest done Command, such as a push, the end of a code review or a merge. Each Fact of the Card
  # may be old then. All are times of a Clock Fact, so a read at the time of the write counts.
  defp unread?(entry, engineer, acted),
    do: written?(entry, hook_at(engineer)) or written?(entry, done_at(acted))

  defp written?(_entry, nil), do: false
  defp written?(entry, at), do: not read_since?(entry, at)

  defp hook_at(%{at: %DateTime{} = at}), do: at
  defp hook_at(_engineer), do: nil

  defp done_at(%{done?: true, at: %DateTime{} = at}), do: at
  defp done_at(_acted), do: nil

  defp read_since?(%{read_at: %DateTime{} = read_at}, at), do: not DateTime.before?(read_at, at)
  defp read_since?(_entry, _at), do: false

  # The Facts of the view that can be unknown, and those that Conductor's own Commands give (conductor#491).
  defp known_facts(card, known, pull_request) do
    done = Map.get(known.done, card, %{})
    entry = known.cards[card] || %{}
    acted = Map.get(known, :acted, %{})[card]

    %{
      unreported: unreported(entry, known.unreported[card]),
      waiting?: waiting?(card, known.waiting),
      place: Map.get(known, :places, %{})[card],
      queued: Map.get(known, :queued, %{})[card],
      merged?: merged?(pull_request, done[:merged]),
      ending?: Map.get(done, :ending) == true,
      acted: acted,
      known_from: Map.get(known, :known_from),
      unread?: unread?(entry, known.engineers[card], acted)
    }
  end

  defp waiting?(_card, :unknown), do: :unknown
  defp waiting?(card, waiting), do: card in waiting

  # True when the Card's pull request is merged: the GitHost Sensor read it, or Conductor merged its head
  # (conductor#491).
  defp merged?(%{merged: true}, _head), do: true
  defp merged?(_pull_request, nil), do: false
  defp merged?(%{head: head}, merged), do: head == merged
  defp merged?(nil, _merged), do: true

  # True when the Card has the label that marks it irreversible: only the Owner merges it (conductor#94).
  defp irreversible?(%Card{labels: labels}), do: Card.irreversible?(labels)
  defp irreversible?(_card), do: false

  # The text of the failed Command of a Card that Oban runs again or stopped, for its `conductor-error` Stop
  # (conductor#284, conductor#309).
  defp failed_text(nil), do: nil
  defp failed_text(failed), do: FailedCommands.text(failed)

  # The open blockers of a Card that the Owner moved into Build or Review (conductor#122).
  defp blockers(%{column: column, blockers: blockers}) when column in ["Build", "Review"],
    do: blockers

  defp blockers(_facts), do: []

  # The required checks with no status on `commit`, and the time that "No CI started after" passes for it
  # (conductor#122). `commit` is the newest commit of a Card whose walk stops at RequiredChecksReported
  # (`Conductor.Core.Stops.unreported_head/1`). The time is the Git host's time of the newest push, `pushed_at`, plus
  # that wait (conductor#533). So a restart keeps the end of the wait. nil when each one reported, or with no push
  # time. The required checks of a Card in Build can name an older commit than its pull request's head. They are then
  # unknown: the StateKeeper did not read the checks of the head yet (conductor#491).
  defp unreported(
         %{
           walk: %{stage: :build},
           facts: %{
             required_checks: %{commit: commit},
             pull_request: %{head: head, merged: false}
           }
         },
         nil
       )
       when is_binary(head) and commit != head,
       do: :unknown

  defp unreported(
         %{facts: %{required_checks: checks, pull_request: %{pushed_at: pushed_at}}},
         commit
       )
       when is_binary(commit) and is_integer(pushed_at),
       do: %{
         commit: commit,
         checks: checks.required -- checks.reported,
         over: DateTime.add(DateTime.from_unix!(pushed_at), no_ci_started_after())
       }

  defp unreported(_entry, _commit), do: nil

  # The seconds after which a check that has no status names itself on the Card's Stop: the setting
  # `NO_CI_STARTED_AFTER` (config :conductor, :no_ci_started_after), 10 minutes when it is not set.
  defp no_ci_started_after, do: Application.get_env(:conductor, :no_ci_started_after) || 600

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`): the unreachable Sensors of `sensors` (conductor#205) and the last
  failed Deploy `deploy_failed` (conductor#213) first, then the open Stops at `now`, the time of the last Clock Fact; no
  Stop before the first one. `:error` when the read fails.
  """
  @spec to_do(DateTime.t() | nil, map() | nil, sensor_reads(), role()) ::
          {:ok, [item()]} | :error
  def to_do(now, deploy_failed, sensors, role) do
    with {:ok, items} <- stop_items(now, role),
         do: {:ok, ToDo.sensors(sensors, role) ++ ToDo.deploy(deploy_failed, role) ++ items}
  end

  defp stop_items(nil, _role), do: {:ok, []}

  defp stop_items(now, role) do
    with {:ok, open} <- StopTable.open(), do: {:ok, ToDo.for_role(Map.values(open), role, now)}
  end

  # The rules that the text of a Card in Build or Review breaks (conductor#199): a Card in Draft waits for the Owner's
  # move, and a Card in Done is closed.
  defp spec(%{column: column, spec: spec}) when column in ["Build", "Review"], do: spec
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
