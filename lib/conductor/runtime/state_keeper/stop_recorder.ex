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
  Clock Fact (`log_action/2`), and reads the log of a Card (`actions_of/1`). At each Clock Fact `StateKeeper.StopWrites`
  has the helper `StateKeeper.PerformanceRecorder` write the merge history of each Card (conductor#94): the move into
  Build, the green CI and the merge. The time since a green pull request waits in Review comes from that history, so a
  restart keeps it, and the merge budget comes from the newest merges. The time since a Card in Build waits on a
  required check with no status stays in memory only: a restart starts it again (conductor#122). A `DeployFailed` Fact
  of a new commit marks the newest merge as one whose Deploy failed. Through the same helper it serves the Punch list of
  the Stops and the Performance measures, and saves the measures of each due period.

  It also keeps the failed reads in a row of each pull Sensor, from its `SensorRead` Facts, in memory only
  (`Conductor.Core.ToDo.put_read/2`, conductor#205), and puts each unreachable Sensor first on the Owner's list. After a
  restart each Sensor is reachable until two of its reads fail again.

  It keeps the state of each running AI session from its hooks through its helper `StateKeeper.SessionStates`
  (conductor#121). At each Clock Fact the state of each running Engineer of the newest `Engineers` Fact goes into the
  view of its Card, and at each `Engineers` Fact the state of the TechLead's running session goes to
  `StateKeeper.ToDoRecorder`.

  It keeps the Facts of no one Card that wait for the next Clock Fact. So it also keeps the newest `ReviewScores` Fact
  of each Card, and at each Clock Fact hands them to its helper `StateKeeper.ScoreRecorder`, which records their Score
  rows and runs the weekly pass of the TechLead's refactor list (conductor#210). The pass gives no Event.

  It keeps the results of Conductor's own Commands that the Stops read (conductor#491), in memory only, from each
  entry of the Action log (`Conductor.Core.CommandResults`): the merge that Conductor ran, until the walk of the Card
  leaves Review, and the ask to end the Card's session, until no Engineer runs on the Card. An `Engineers` Fact after
  the ask that still finds the session makes the ask a Fact that the session did not end. So a Stop never contradicts
  a Command that is done, though no Sensor read its change yet. After a restart the Sensors read each change again. A
  move or a put in Draft gives a `Column` Fact instead, which `log_action/2` hands back to the StateKeeper. It also
  keeps the newest Command that moves each Card, and the time of its own first Clock Fact (conductor#496): a Card that
  waits on Conductor's next Command waits from the later of the two, so a restart starts that wait again.

  It follows the TechLead's to-do list in the TechLead's session through its helper `StateKeeper.ToDoRecorder`
  (conductor#275), in memory only: at each Clock Fact the list to type and the Waits that the TechLead did not see, at
  each `Engineers` Fact the lists that the TechLead read, and at each entry of the Action log the lists that
  `tell_tech_lead` typed. The Owner's list holds each Wait that the TechLead did not see.
  """

  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder
  alias Conductor.Runtime.StateKeeper.ScoreRecorder
  alias Conductor.Runtime.StateKeeper.SessionStates
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopView
  alias Conductor.Runtime.StateKeeper.StopWrites
  alias Conductor.Runtime.StateKeeper.ToDoRecorder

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
  What the helper keeps between two Facts: the newest Engineers, the state of each AI session from its hooks, the time
  since each Card in Build waits on a required check with no status on its newest commit
  (conductor#122), the time since each Engineer starts with no hook yet (conductor#472), the day of the last delete, the Card and the id of each open Stop that showed, the time of the
  last Clock Fact, the last failed Deploy of Conductor, the Score rows that wait for the next Clock Fact, the
  failed reads in a row of each pull Sensor, what it knows of the TechLead's list in the TechLead's session, and the
  results of Conductor's own Commands by Card (conductor#491): the head that Conductor merged, and the ask to end the
  session; and the newest Command that moves each open Card (`acted`), and the time of its first Clock Fact
  (`known_from`): it knows no Command that ran before it (conductor#496).
  """
  @type t :: %{
          engineers: list(),
          sessions: SessionStates.t(),
          unreported: map(),
          starting: map(),
          cleaned_on: term(),
          shown: StopWrites.shown(),
          now: DateTime.t() | nil,
          deploy_failed: map() | nil,
          scores: ScoreRecorder.t(),
          sensors: StopView.sensor_reads(),
          to_do: ToDoRecorder.t(),
          done: %{binary() => StopView.done()},
          acted: %{binary() => StopView.acted()},
          known_from: DateTime.t() | nil
        }

  @typedoc "One row of the `stops` table."
  @type stop :: StopTable.stop()

  @doc "What the helper keeps before its first Fact. It makes the table of `Conductor.Turns`, which the caller owns."
  @spec new() :: t()
  def new,
    do: %{
      engineers: [],
      sessions: SessionStates.new(),
      unreported: %{},
      starting: %{},
      cleaned_on: nil,
      shown: StopWrites.none_shown(),
      now: nil,
      deploy_failed: nil,
      scores: ScoreRecorder.new(),
      sensors: %{},
      to_do: ToDoRecorder.new(),
      done: %{},
      acted: %{},
      known_from: nil
    }

  @typedoc "One lane of the Progress page (`StateKeeper.ProgressView`, conductor#182)."
  @type lane :: PerformanceRecorder.lane()

  @doc """
  The lanes of the Progress page (`StateKeeper.ProgressView.lanes/4`) at the time of the last Clock Fact: each Card of
  `cards` in Build or Review whose Engineer runs, by the newest `Engineers` Fact, with the state of its session, then
  each Card of `waiting`, the build queue, in its order (conductor#575), and its title from `dependencies`, the newest
  `Dependencies` Fact or nil.
  """
  @spec lanes(t(), map(), [binary()], map() | nil) ::
          {:ok, %{now: DateTime.t() | nil, lanes: [lane()]}} | :error
  def lanes(stops, cards, waiting, dependencies),
    do:
      PerformanceRecorder.lanes(
        cards,
        {with_states(stops, stops.engineers), waiting},
        dependencies,
        stops.now
      )

  @doc "The roadmap graph of `dependencies` (`StateKeeper.ProgressView.roadmap/1`)."
  defdelegate roadmap(dependencies), to: PerformanceRecorder

  @doc "The ISO week `week` and the `count - 1` weeks before it (`Conductor.Core.Measures.weeks/2`)."
  defdelegate weeks(week, count), to: PerformanceRecorder

  @doc "The open Stops by Card, read through `StateKeeper.StopTable`; `:error` when the read fails (conductor#542)."
  defdelegate open(), to: StopTable

  @doc "The Stops of `card`, the oldest start first, read through `StateKeeper.StopTable`; `:error` when the read fails."
  defdelegate of_card(card), to: StopTable

  @doc "The Punch list of the Stops at the time of the last Clock Fact (`StateKeeper.PerformanceRecorder`)."
  @spec punch_list(t()) :: {:ok, map()} | :error
  def punch_list(stops), do: PerformanceRecorder.punch_list(stops.now)

  @doc "The periods whose measures are due at the time of the last Clock Fact (`StateKeeper.PerformanceRecorder`)."
  @spec measures_due(t()) :: {:ok, [map()]} | :error
  def measures_due(stops), do: PerformanceRecorder.measures_due(stops.now)

  @doc "Saves the measures of a `MeasureInputs` Fact at the time of the last Clock Fact; `:error` before the first."
  @spec save_measures(t(), struct()) :: :ok | :error
  def save_measures(stops, fact), do: PerformanceRecorder.save_measures(stops.now, fact)

  @doc "The saved measures of `period`, or of the newest week for nil (`StateKeeper.PerformanceRecorder`)."
  defdelegate measures(period), to: PerformanceRecorder

  @doc "The time of the last Clock Fact, in Unix seconds, for `StateKeeper.now/0` (conductor#126)."
  @spec now(t()) :: integer()
  def now(%{now: now}), do: DateTime.to_unix(now)

  @doc """
  Keeps the last failed Deploy of a `DeployFailed` Fact, for the TechLead's to-do list (conductor#213). A failed Deploy
  of a new commit marks the newest merge of the merge history (conductor#94), for the change failure rate.
  """
  @spec keep_deploy_failed(t(), %{required(:log_tail) => term()}) :: t()
  def keep_deploy_failed(stops, fact) do
    _marked = PerformanceRecorder.deploy_failed(stops.deploy_failed, fact)
    %{stops | deploy_failed: fact}
  end

  @doc "Counts the end of one read of a pull Sensor, a `SensorRead` Fact (conductor#205)."
  @spec keep_sensor_read(t(), %{required(:sensor) => atom(), required(:result) => atom()}) :: t()
  def keep_sensor_read(stops, fact),
    do: %{stops | sensors: StopView.put_read(stops.sensors, fact)}

  @doc "Keeps the `ReviewScores` Fact `fact` of a Card, for the next Clock Fact (conductor#210)."
  @spec keep_scores(t(), ScoreRecorder.fact()) :: t()
  def keep_scores(stops, fact), do: %{stops | scores: ScoreRecorder.keep(stops.scores, fact)}

  @doc "The TechLead's newest weekly refactor list (`StateKeeper.ScoreRecorder.newest/0`)."
  defdelegate refactor_list(), to: ScoreRecorder, as: :newest

  @typedoc "One run of a Command for the Action log (conductor#59)."
  @type action :: ActionTable.entry()

  @doc """
  Writes `action` into the Action log at the time of the last Clock Fact (conductor#59): `:ok`, or `:error` when the
  write fails or no Clock Fact came yet. A run of `tell_tech_lead` that typed marks the list as typed (conductor#275).

  In the same call it keeps the result of the run as a Fact of its Card (`Conductor.Core.CommandResults`,
  conductor#491), also when the write fails: the merge and the ask to end the session for the Stops, and each new
  column as a `Column` Fact that it gives back for the StateKeeper to put. It keeps the run as the Card's newest
  Command when the Command moves the Card (`StateKeeper.StopView.keep_acted/3`, conductor#496).
  """
  @spec log_action(t(), action()) :: {:ok | :error, t(), [StopView.column()]}
  def log_action(stops, action) do
    {done, columns} = StopView.keep_done(stops.done, action, stops.now)
    acted = StopView.keep_acted(stops.acted, action, stops.now)
    {result, stops} = write_action(%{stops | done: done, acted: acted}, action)
    {result, stops, columns}
  end

  defp write_action(%{now: nil} = stops, _action), do: {:error, stops}

  defp write_action(%{now: now} = stops, action),
    do:
      {ActionTable.write(action, now),
       %{stops | to_do: ToDoRecorder.typed(stops.to_do, action, now)}}

  @doc "The Action log of `card`, oldest first, read through `StateKeeper.ActionTable`; `:error` when the read fails."
  defdelegate actions_of(card), to: ActionTable, as: :of_card

  @typedoc "One hook of an AI session, an `EngineerHook` Fact (conductor#121)."
  @type hook :: struct()

  @doc """
  Records `hook` in the state of its session (`StateKeeper.SessionStates.record/2`) at the time of the last Clock
  Fact, and gives it with its time and its number. Before the first Clock Fact, nothing is recorded (`:no_time`).
  """
  @spec record_hook(t(), hook()) :: {t(), hook() | :no_time}
  def record_hook(%{now: nil} = stops, _hook), do: {stops, :no_time}

  def record_hook(stops, hook) do
    {sessions, hook} = SessionStates.record(stops.sessions, %{hook | at: stops.now})
    {%{stops | sessions: sessions}, hook}
  end

  @doc "Removes the state of the session of `card`, whose session ended (a `SessionEnd` Fact, conductor#121)."
  @spec forget_session(t(), binary()) :: t()
  def forget_session(stops, card),
    do: %{stops | sessions: SessionStates.forget(stops.sessions, card)}

  @doc "The TechLead's last reply while it is between turns (`StateKeeper.SessionStates.last_reply/1`), or nil."
  @spec last_reply(t()) :: binary() | nil
  def last_reply(stops), do: SessionStates.last_reply(stops.sessions)

  # The running Engineers `engineers`, each with the state of its session (`StateKeeper.SessionStates`).
  defp with_states(stops, engineers), do: SessionStates.with_states(stops.sessions, engineers)

  @doc """
  Keeps the Engineers of an `Engineers` Fact, for the next Clock Fact, and removes the state of each session that no
  longer runs. It marks each ask to end a session that still runs (`StateKeeper.StopView.seen_running/2`,
  conductor#491). It hands the state of the TechLead's running session to `StateKeeper.ToDoRecorder` (conductor#275).
  """
  @spec keep_engineers(t(), %{required(:engineers) => list(), optional(:tech_lead) => term()}) ::
          t()
  def keep_engineers(stops, %{engineers: engineers} = fact) do
    {sessions, tech_lead} = SessionStates.keep_running(stops.sessions, fact)

    %{
      stops
      | engineers: engineers,
        sessions: sessions,
        to_do: ToDoRecorder.line(stops.to_do, tech_lead),
        done: StopView.seen_running(stops.done, engineers)
    }
  end

  @doc """
  At a `Clock` Fact, writes the changes to the Stops at its time of each Card that `cards` (the StateKeeper's Cards)
  holds, that an Engineer runs on, or that has an open Stop, then deletes the old Stops once a day. Then records the
  Score rows that wait, and runs the weekly pass (`StateKeeper.ScoreRecorder.update/3`). `queue` is the newest
  `BuildQueue` Event of the StateKeeper (nil before the first one): each Card it holds waits its turn for an Engineer
  (conductor#359), each Card of its merge queue with Cards ahead waits its turn to merge (conductor#548), and each Card whose start it names starts its Engineer (conductor#472). Gives the `StopChanged` Events of the Clock Fact, then the Events of the TechLead's list
  (`StateKeeper.ToDoRecorder.clock/3`), for the StateKeeper to publish.
  """
  @spec update(
          t(),
          %{required(:now) => DateTime.t()},
          map(),
          %{
            required(:waiting) => [binary()],
            required(:starting) => [binary()],
            optional(:merging) => [BuildQueue.repo()]
          }
          | nil
        ) ::
          {t(), [StopWrites.event() | ToDoRecorder.event()]}
  def update(stops, %{now: now}, cards, queue) do
    unreported = unreported_since(cards, stops.unreported, now)
    engineers = by_card(with_states(stops, stops.engineers))
    starting = starting_since(stops.starting, queue, engineers, now)
    done = StopView.still_done(stops.done, cards, engineers)
    acted = StopView.still_acted(stops.acted, cards)
    known_from = stops.known_from || now

    times =
      with_queue(
        %{
          unreported: unreported,
          starting: starting,
          done: done,
          acted: acted,
          known_from: known_from
        },
        queue
      )

    events = StopWrites.record(cards, engineers, times, now)
    {events, shown} = StopWrites.once(events, stops.shown)
    {to_do, to_do_events} = ToDoRecorder.clock(stops.to_do, stops, now)

    {%{
       stops
       | unreported: unreported,
         starting: starting,
         done: done,
         acted: acted,
         known_from: known_from,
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

  # The time since each Engineer starts (conductor#472): a Card whose start the newest Build queue names, or whose
  # running session sent no hook yet. It keeps the time of the last Clock Fact for a Card that still starts, else now.
  # It lives in memory: a restart starts the start budget again.
  defp starting_since(starting, queue, engineers, now) do
    queued = if queue, do: queue.starting, else: []
    hookless = for {card, %{hook: nil}} <- engineers, do: card

    for card <- queued ++ hookless, into: %{}, do: {card, starting[card] || now}
  end

  # `times` with what the newest Build queue tells the Stops: the Cards that it holds, and the place of each Card in the
  # merge queue and in the build queue (conductor#575).
  defp with_queue(times, queue),
    do:
      for(
        {key, value} <- times,
        into: %{waiting: waiting(queue), queued: queued(queue), places: places(queue)},
        do: {key, value}
      )

  # The Cards that the newest Build queue holds: unknown before the first one (conductor#491).
  defp waiting(%{waiting: waiting}), do: waiting
  defp waiting(nil), do: :unknown

  # The count of the Cards ahead of each Card in the merge queue of its repo (conductor#548); none before the first
  # Build queue.
  defp queued(%{merging: merging}), do: BuildQueue.ahead(merging)
  defp queued(_queue), do: %{}

  # The count of the Cards ahead of each Card in the build queue (conductor#575); none before the first Build queue.
  defp places(%{waiting: waiting}), do: BuildQueue.places(waiting)
  defp places(_queue), do: %{}

  defp by_card(engineers),
    do: for(engineer <- engineers, into: %{}, do: {engineer.card, engineer})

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
  # It lives in memory: a restart starts "No CI started after" again.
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
end
