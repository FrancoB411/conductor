defmodule Conductor.Runtime.StateKeeper.StopRecorder do
  @moduledoc """
  The helper of the StateKeeper that writes the Stops of each Card in the `stops` table (conductor#53;
  docs/decisions/0026-record-stops-before-checks.md), as the harness's WaitRecorder helps its StateKeeper. Only the
  StateKeeper calls it, so the StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  At each Clock Fact its helper `StateKeeper.StopWrites` reads the view of each Card through `StateKeeper.StopView`,
  asks `Conductor.Core.Stops` for the changes, and writes them through `StateKeeper.StopTable`, which logs a failed
  read or write and never crashes the StateKeeper. It writes the `stops` table, and the Score tables through
  `StateKeeper.ScoreRecorder`: no Fact and no Command.

  `StateKeeper.StopWrites` also asks `Conductor.Core.Stops.notices/3` what the Owner must see of each open Stop
  (conductor#83). It writes `delayed_at` once, when the Stop passes its time budget, and returns one `StopChanged` Event
  for each notice; the StateKeeper publishes them. It names no EventBus, so it publishes nothing itself. It keeps the
  ids of the Stops that it showed, in memory only, so a shown Stop gives its Event once. After a restart the first
  Clock Fact gives the Event of each long open Stop again, and ObanUniqueJob drops the repeated Command. It keeps the
  time of the last Clock Fact too, so the to-do list of a Role (`Conductor.Core.ToDo`) reads the time from the Clock,
  not from the system.

  It owns the size of the table (guides/architecture/capacity.md): one open Stop for each Card at most (a unique index),
  and once a day it deletes the Stops that ended more than 56 days ago (`Conductor.Runtime.Storage.Stop` states the
  size). In the same daily delete it has `StateKeeper.ActionTable` delete the old Action log (conductor#59;
  `Conductor.Runtime.Storage.Action` states the size). It writes each entry of the Action log at the time of the last
  Clock Fact (`log_action/2`), and reads the log of a Card (`actions_of/1`). The time since a green pull request waits
  in Review stays in the StateKeeper's memory only: a restart starts its Time budget again. So does the time since a
  Card in Build waits on a required check with no status (conductor#122).

  It also keeps the failed reads in a row of each pull Sensor, from its `SensorRead` Facts, in memory only
  (`Conductor.Core.ToDo.put_read/2`, conductor#205), and puts each unreachable Sensor first on the Owner's list. After a
  restart each Sensor is reachable until two of its reads fail again.

  It keeps the state of each running AI session from its hooks, an `Engineer` by session (conductor#121): each
  `EngineerHook` Fact gets the next sequence number of its session, and `Conductor.Core.EngineerState` gives the new
  state. It writes into `Conductor.Turns` whether the session is between turns, for the Commands. At each Clock Fact
  the state of each running Engineer of the newest `Engineers` Fact goes into the view of its Card. It keeps one state
  for each running session: the `SessionEnd` Fact of a Card removes its state, and an `Engineers` Fact removes the
  state of each session that no longer runs, the TechLead's too.

  It keeps the Facts of no one Card that wait for the next Clock Fact. So it also keeps the newest `ReviewScores` Fact
  of each Card, and at each Clock Fact hands them to its helper `StateKeeper.ScoreRecorder`, which records their Score
  rows and runs the weekly pass of the TechLead's refactor list (conductor#210). The pass gives no Event.

  It hands each refusal by the AI Coding Tool's own guard to its helper `StateKeeper.RefusalRecorder` (conductor#222).
  At each Clock Fact, the newest refusal of a Card that no prompt answered goes into the view of the Card, so
  `Conductor.Core.Stops` gives the Wait `guard-refused`.

  It follows the TechLead's to-do list in the TechLead's session through its helper `StateKeeper.ToDoRecorder`
  (conductor#275), in memory only: at each Clock Fact the list to type and the Waits that the TechLead did not see, at
  each `Engineers` Fact the lists that the TechLead read, and at each entry of the Action log the lists that
  `tell_tech_lead` typed. The Owner's list holds each Wait that the TechLead did not see.
  """

  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.RefusalRecorder
  alias Conductor.Runtime.StateKeeper.ScoreRecorder
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopView
  alias Conductor.Runtime.StateKeeper.StopWrites
  alias Conductor.Runtime.StateKeeper.ToDoRecorder
  alias Conductor.Turns

  # The days that the table keeps a Stop after its end.
  @keep_days 56

  # The days that the Action log keeps the entries of a Card that is not open after its newest, and an entry of a key
  # that is not a Card (conductor#59).
  @keep_log_days 30

  @typedoc """
  A Fact of no one Card that the helper takes: the `Engineers` of a Poller pass, the `Clock`'s time, or the last
  `DeployFailed` (conductor#213), or a `SensorRead` (conductor#205). The helper matches each by its one field, so it
  names no Fact module.
  """
  @type fact ::
          %{required(:engineers) => list()}
          | ScoreRecorder.fact()
          | %{required(:now) => term()}
          | %{required(:log_tail) => term()}
          | %{required(:sensor) => atom(), required(:result) => atom()}

  @typedoc """
  What the helper keeps between two Facts: the newest Engineers, the state of each AI session from its hooks, the time since each Card in Review has its pull
  request green, the time since each Card in Build waits on a required check with no status on its newest commit
  (conductor#122), the day of the last delete, the Card and the id of each open Stop that showed on its Card, the time of the
  last Clock Fact, the last failed Deploy of Conductor, the Score rows that wait for the next Clock Fact, the
  failed reads in a row of each pull Sensor, and what it knows of the TechLead's list in the TechLead's session.
  """
  @type t :: %{
          engineers: list(),
          sessions: %{EngineerHook.session() => Engineer.t()},
          green: map(),
          unreported: map(),
          cleaned_on: term(),
          shown: MapSet.t(),
          now: DateTime.t() | nil,
          deploy_failed: map() | nil,
          scores: ScoreRecorder.t(),
          sensors: StopView.sensor_reads(),
          to_do: ToDoRecorder.t()
        }

  @typedoc "One row of the `stops` table."
  @type stop :: StopTable.stop()

  @doc "What the helper keeps before its first Fact."
  @spec new() :: t()
  def new,
    do: %{
      engineers: [],
      sessions: %{},
      green: %{},
      unreported: %{},
      cleaned_on: nil,
      shown: MapSet.new(),
      now: nil,
      deploy_failed: nil,
      scores: ScoreRecorder.new(),
      sensors: %{},
      to_do: ToDoRecorder.new()
    }

  @doc "The Stops of `card`, the oldest start first, read through `StateKeeper.StopTable`; `:error` when the read fails."
  defdelegate of_card(card), to: StopTable

  @doc "The time of the last Clock Fact, in Unix seconds, for `StateKeeper.now/0` (conductor#126)."
  @spec now(t()) :: integer()
  def now(%{now: now}), do: DateTime.to_unix(now)

  @doc "Keeps the last failed Deploy of a `DeployFailed` Fact, for the TechLead's to-do list (conductor#213)."
  @spec keep_deploy_failed(t(), %{required(:log_tail) => term()}) :: t()
  def keep_deploy_failed(stops, fact), do: %{stops | deploy_failed: fact}

  @doc "Counts the end of one read of a pull Sensor, a `SensorRead` Fact (conductor#205)."
  @spec keep_sensor_read(t(), %{required(:sensor) => atom(), required(:result) => atom()}) :: t()
  def keep_sensor_read(stops, fact),
    do: %{stops | sensors: StopView.put_read(stops.sensors, fact)}

  @doc "Keeps the `ReviewScores` Fact `fact` of a Card, for the next Clock Fact (conductor#210)."
  @spec keep_scores(t(), ScoreRecorder.fact()) :: t()
  def keep_scores(stops, fact), do: %{stops | scores: ScoreRecorder.keep(stops.scores, fact)}

  @doc "The TechLead's newest weekly refactor list (`StateKeeper.ScoreRecorder.newest/0`)."
  defdelegate refactor_list(), to: ScoreRecorder, as: :newest

  @typedoc "A refusal by the AI Coding Tool's own guard (conductor#222)."
  @type refusal :: RefusalRecorder.refusal()

  @doc "Records `refusal` with the Facts of its Card (`StateKeeper.RefusalRecorder.record/2`)."
  defdelegate record_refusal(refusal, facts), to: RefusalRecorder, as: :record

  @typedoc "One run of a Command for the Action log (conductor#59)."
  @type action :: ActionTable.entry()

  @doc """
  Writes `action` into the Action log at the time of the last Clock Fact (conductor#59): `:ok`, or `:error` when the
  write fails or no Clock Fact came yet. A run of `tell_tech_lead` that typed marks the list as typed (conductor#275).
  """
  @spec log_action(t(), action()) :: {:ok | :error, t()}
  def log_action(%{now: nil} = stops, _action), do: {:error, stops}

  def log_action(%{now: now} = stops, action),
    do:
      {ActionTable.write(action, now),
       %{stops | to_do: ToDoRecorder.typed(stops.to_do, action, now)}}

  @doc "The Action log of `card`, oldest first, read through `StateKeeper.ActionTable`; `:error` when the read fails."
  defdelegate actions_of(card), to: ActionTable, as: :of_card

  @doc """
  Records `hook`, an `EngineerHook` Fact, in the state of its session (conductor#121): gives it the next sequence
  number of the session, and writes into `Conductor.Turns` whether the session is between turns. Gives the Fact with
  its number.
  """
  @spec record_hook(t(), EngineerHook.t()) :: {t(), EngineerHook.t()}
  def record_hook(stops, %EngineerHook{session: session} = hook) do
    before = stops.sessions[session]
    hook = %{hook | seq: if(before, do: before.seq, else: 0) + 1}
    engineer = EngineerState.next(before, hook)
    :ok = Turns.put(session, EngineerState.between_turns?(engineer))
    {%{stops | sessions: Map.put(stops.sessions, session, engineer)}, hook}
  end

  @doc "Removes the state of the session of `card`, whose session ended (a `SessionEnd` Fact, conductor#121)."
  @spec forget_session(t(), String.t()) :: t()
  def forget_session(stops, card) do
    :ok = Turns.delete(card)
    %{stops | sessions: Map.delete(stops.sessions, card)}
  end

  @doc """
  The running Engineers `engineers` of an `Engineers` Fact, each with the state of its session from its hooks
  (conductor#121). An Engineer whose session sent no hook yet stays as the Fact gives it.
  """
  @spec with_states(t(), [Engineer.t()]) :: [Engineer.t()]
  def with_states(stops, engineers) do
    for engineer <- engineers do
      case stops.sessions[engineer.card] do
        nil -> engineer
        state -> %{state | card: engineer.card, session: engineer.session}
      end
    end
  end

  @doc """
  Keeps the Engineers of an `Engineers` Fact, for the next Clock Fact, and removes the state of each session that no
  longer runs. It hands the state of the TechLead's running session to `StateKeeper.ToDoRecorder` (conductor#275).
  """
  @spec keep_engineers(t(), %{required(:engineers) => list(), optional(:tech_lead) => term()}) ::
          t()
  def keep_engineers(stops, %{engineers: engineers} = fact) do
    tech_lead? = Map.get(fact, :tech_lead) == :running
    running = MapSet.new(engineers, & &1.card)
    running = if tech_lead?, do: MapSet.put(running, :tech_lead), else: running
    {kept, ended} = Map.split_with(stops.sessions, fn {session, _state} -> session in running end)
    for {session, _state} <- ended, do: :ok = Turns.delete(session)
    line = if tech_lead?, do: tech_lead_line(kept[:tech_lead])

    %{stops | engineers: engineers, sessions: kept, to_do: ToDoRecorder.line(stops.to_do, line)}
  end

  # The TechLead's state, as `Conductor.Core.ToDoReads` reads it: an `Engineer` of the key `tech-lead`.
  defp tech_lead_line(nil), do: nil
  defp tech_lead_line(state), do: %{state | card: "tech-lead", session: "tech-lead"}

  @doc """
  At a `Clock` Fact, writes the changes to the Stops at its time of each Card that `cards` (the StateKeeper's Cards)
  holds, that an Engineer runs on, or that has an open Stop, then deletes the old Stops once a day. Then records the
  Score rows that wait, and runs the weekly pass (`StateKeeper.ScoreRecorder.update/3`). Gives the `StopChanged` Events
  of the Clock Fact, then the Events of the TechLead's list (`StateKeeper.ToDoRecorder.clock/3`), for the StateKeeper
  to publish.
  """
  @spec update(t(), %{required(:now) => DateTime.t()}, map()) ::
          {t(), [StopWrites.event() | ToDoRecorder.event()]}
  def update(stops, %{now: now}, cards) do
    green = green_since(cards, stops.green, now)
    unreported = unreported_since(cards, stops.unreported, now)
    times = %{green: green, unreported: unreported}
    events = StopWrites.record(cards, by_card(with_states(stops, stops.engineers)), times, now)
    {events, shown} = once(events, stops.shown)
    {to_do, to_do_events} = ToDoRecorder.clock(stops.to_do, stops, now)

    {%{
       stops
       | green: green,
         unreported: unreported,
         cleaned_on: clean(stops.cleaned_on, now, open(cards)),
         shown: shown,
         now: now,
         scores: ScoreRecorder.update(stops.scores, now, cards),
         to_do: to_do
     }, events ++ to_do_events}
  end

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`, through `StateKeeper.StopView`): the unreachable Sensors
  (conductor#205) and the last failed Deploy (conductor#213) first, then the open Stops at the time of the last Clock
  Fact, none before the first one. The Owner's list ends with each Wait that the TechLead did not see in time
  (`not-acknowledged`, conductor#275). `:error` when the read fails.
  """
  @spec to_do(t(), StopView.role()) :: {:ok, [StopView.item() | map()]} | :error
  def to_do(stops, role) do
    with {:ok, items} <- StopView.to_do(stops.now, stops.deploy_failed, stops.sensors, role),
         do: {:ok, items ++ not_acknowledged(stops, role)}
  end

  defp not_acknowledged(stops, :owner), do: ToDoRecorder.owner_items(stops.to_do, stops.now)
  defp not_acknowledged(_stops, _role), do: []

  defp by_card(engineers),
    do: for(engineer <- engineers, into: %{}, do: {engineer.card, engineer})

  # Keeps the first `:shown` Event of each Stop only, and forgets a Stop when it ends. A Stop is known by its Card and
  # its id: SQLite can give the id of a deleted row to a new one.
  defp once(events, shown) do
    events = Enum.reject(events, &(&1.change == :shown and {&1.card, &1.stop} in shown))

    Enum.reduce(events, {events, shown}, fn
      %{change: :shown} = event, {events, shown} ->
        {events, MapSet.put(shown, {event.card, event.stop})}

      %{change: :ended} = event, {events, shown} ->
        {events, MapSet.delete(shown, {event.card, event.stop})}

      _event, acc ->
        acc
    end)
  end

  # Deletes the Stops that ended more than 56 days before `now`, and the old Action log (conductor#59), once a day: it
  # returns the day of the last delete that worked, so a failed delete runs again at the next Clock Fact.
  defp clean(cleaned_on, now, open) do
    today = DateTime.to_date(now)

    cond do
      cleaned_on == today -> today
      deleted?(now, open) -> today
      true -> cleaned_on
    end
  end

  defp deleted?(now, open) do
    stops = StopTable.delete_ended_before(DateTime.add(now, -@keep_days, :day))
    actions = ActionTable.delete_old(open, DateTime.add(now, -@keep_log_days, :day))
    stops == :ok and actions == :ok
  end

  # The open Cards of `cards`, the StateKeeper's Cards: each one that is not Done.
  defp open(cards),
    do: for({card, %{walk: walk}} <- cards, not match?(%{stage: :done}, walk), do: card)

  # The time since each Card in Build waits on a required check with no status on its newest commit (conductor#122):
  # kept from the last Clock Fact for the same commit, else now. The key is the Card; the value its commit and time.
  # It lives in memory, as the time of a green pull request does: a restart starts "No CI started after" again.
  defp unreported_since(cards, unreported, now) do
    for {card, %{facts: facts, walk: %{stage: :build}}} <- cards,
        commit = StopView.unreported_commit(facts),
        commit != nil,
        into: %{} do
      case unreported[card] do
        {^commit, since} -> {card, {commit, since}}
        _new -> {card, {commit, now}}
      end
    end
  end

  # The time since each Card in Review has its pull request green: kept from the last Clock Fact, else now.
  # shortcut: [sc-7918e822] the time lives in memory, so a restart ends an open merge-not-run Stop by card-changed and
  # starts its Time budget again; the upgrade path is conductor#94
  defp green_since(cards, green, now) do
    for {card,
         %{facts: %{pull_request: %{ci: "success", merged: false}}, walk: %{stage: :review}}} <-
          cards,
        into: %{},
        do: {card, green[card] || now}
  end
end
