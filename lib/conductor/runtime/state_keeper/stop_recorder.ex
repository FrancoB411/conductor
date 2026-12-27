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
  has the helper `StateKeeper.PerformanceRecorder` give the green time of each Card and the merge budget (conductor#94,
  conductor#537). The time since a green pull request waits in Review runs from the time that Gitea stamped on its
  green CI. So a late read and a restart keep it. The merge budget comes from the newest merges of the today
  `MeasureInputs` Fact, and is unknown before the first one. The wait of a Card in Build on a required check with no status runs from the Git host's push
  time (conductor#533). The start of an Engineer runs from the insert time of its start job. None of these times lives
  in memory only, so a restart keeps the end of each wait. Through the same helper
  it serves the Punch list of the Stops and the Performance measures, and saves the measures of each due period. It
  keeps the newest today `MeasureInputs` Fact in memory only, and computes today's measures from it at each read
  (conductor#581).

  It also keeps the failed reads in a row of each pull Sensor, from its `SensorRead` Facts, in memory only
  (`Conductor.Core.ToDo.put_read/2`, conductor#205), and puts each unreachable Sensor first on the Owner's list. After a
  restart each Sensor is reachable until two of its reads fail again.

  It keeps the ids of the comments of each open Card that hold a marker with no valid signature, from the newest
  unsigned comments Fact of the Card, in memory only (conductor#760). At each Clock Fact it drops those of a Card that
  is Done or that the StateKeeper does not keep. After a restart the next read of the Card gives them again.

  It also keeps the state of each capacity signal from the newest `CapacityRead` Fact through its helper
  `Conductor.Core.Capacity.Crossings` (conductor#669), in memory only. Its helper `StateKeeper.CiRecorder` keeps the runs of CI
  from the `CiJobs` Facts and the state of each signal of CI (conductor#670), in memory only too.

  It keeps the state of each running AI session from its hooks through its helper `StateKeeper.SessionStates`
  (conductor#121), which drops a late hook of an older session (conductor#764). At each
  Clock Fact the state of each running Engineer of the newest `Engineers` Fact goes into the
  view of its Card, and at each `Engineers` Fact the state of the TechLead's running session goes to
  `StateKeeper.ToDoRecorder`.

  It keeps the Facts of no one Card that wait for the next Clock Fact. So it also keeps the newest `ReviewScores` Fact
  of each Card, and at each Clock Fact hands them to its helper `StateKeeper.ScoreRecorder`, which records their Score
  rows and runs the weekly pass of the TechLead's refactor list (conductor#210). The pass gives no Event.

  It keeps no result of Conductor's own Commands (conductor#545): at each Clock Fact `StateKeeper.StopView` reads each
  done Command from the job queue, the merge and the ask to end a session, and the newest Command that moves each
  Card. It keeps the time of the newest `Engineers` Fact, so an ask to end a session counts as not done only once an
  `Engineers` Fact after it still finds the session (conductor#491). A move or a put in Draft gives a `Column` Fact,
  which `log_action/2` hands back to the StateKeeper. So a restart gives the same Stops.

  It keeps the counts of the refusals (conductor#761) in memory until the next Clock Fact, and has
  `StateKeeper.ScoreRecorder` save them then. A failed write keeps them for the Clock Fact after it. The daily delete
  removes the counts older than 56 days (`Conductor.Runtime.Storage.RefusalCount` states the size).

  It follows the TechLead's to-do list in the TechLead's session through its helper `StateKeeper.ToDoRecorder`
  (conductor#275), in memory only: at each Clock Fact the list to type and the Waits that the TechLead did not see, at
  each `Engineers` Fact the lists that the TechLead read, and at each entry of the Action log the lists that
  `tell_tech_lead` typed. The Owner's list holds each Wait that the TechLead did not see.
  """

  alias Conductor.Core.CommandResults
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder
  alias Conductor.Runtime.StateKeeper.ScoreRecorder
  alias Conductor.Runtime.StateKeeper.SessionStates
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopWrites
  alias Conductor.Runtime.StateKeeper.ToDoRecorder

  # The days that the tables keep a Stop after its end, and the count of a refusal.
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
          | %{required(:card) => binary(), required(:unsigned) => [pos_integer()]}
          | %{required(:repo) => binary(), required(:master_commits) => [map()]}

  @typedoc """
  What the helper keeps between two Facts: the newest Engineers, the state of each AI session from its hooks, the ids of
  those sessions, the day of
  the last delete, the Card and the id of each open Stop that showed, the time of the last Clock Fact, the last failed Deploy of Conductor, the Score rows that wait for the next Clock Fact, the
  failed reads in a row of each pull Sensor, the state of each capacity signal, what it keeps of CI, the newest commits of
  master of each repo (`masters`, conductor#777), what it knows of the TechLead's list in the TechLead's session, the time of
  the Clock Fact before the newest `Engineers` Fact (`engineers_at`), the time of the first Clock Fact since the start
  (`booted_at`, conductor#649), the counts of the refusals that wait for the next Clock Fact (conductor#761), and whether a `BuildOrder` Fact came since the
  start (`ordered?`): the daily delete of the Action log waits for it, so it deletes no log of a Card that the
  StateKeeper did not read yet (conductor#545).
  """
  @type t :: %{
          engineers: list(),
          sessions: SessionStates.t(),
          session_ids: SessionStates.ids(),
          cleaned_on: term(),
          shown: StopWrites.shown(),
          now: DateTime.t() | nil,
          deploy_failed: map() | nil,
          today: struct() | nil,
          scores: ScoreRecorder.t(),
          sensors: ToDoRecorder.sensor_reads(),
          capacity: ToDoRecorder.capacity(),
          ci: ToDoRecorder.ci(),
          masters: %{binary() => [map()]},
          to_do: ToDoRecorder.t(),
          unsigned: %{binary() => [pos_integer()]},
          engineers_at: DateTime.t() | nil,
          booted_at: DateTime.t() | nil,
          refusals: ScoreRecorder.refusals(),
          ordered?: boolean()
        }

  @typedoc "One row of the `stops` table."
  @type stop :: StopTable.stop()

  @doc "What the helper keeps before its first Fact. It makes the table of `Conductor.Turns`, which the caller owns."
  @spec new() :: t()
  def new,
    do: %{
      engineers: [],
      sessions: SessionStates.new(),
      session_ids: %{},
      cleaned_on: nil,
      shown: StopWrites.none_shown(),
      now: nil,
      deploy_failed: nil,
      today: nil,
      scores: ScoreRecorder.new(),
      sensors: %{},
      capacity: %{},
      ci: ToDoRecorder.new_ci(),
      masters: %{},
      to_do: ToDoRecorder.new(),
      unsigned: %{},
      engineers_at: nil,
      booted_at: nil,
      refusals: %{},
      ordered?: false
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

  @doc """
  Records a `MeasureInputs` Fact at the time of the last Clock Fact (`StateKeeper.PerformanceRecorder.record_measures/3`).
  It saves the measures of a due period, or it keeps the Fact of today. A new Fact of today gives its `MeasuresChanged`
  Event. `:error` before the first Clock Fact.
  """
  @spec record_measures(t(), struct()) :: {:ok | :error, t(), [PerformanceRecorder.event()]}
  def record_measures(stops, fact) do
    {result, today, events} = PerformanceRecorder.record_measures(stops.today, stops.now, fact)
    {result, %{stops | today: today}, events}
  end

  @doc "Today's measures by the hour at the time of the last Clock Fact (`StateKeeper.PerformanceRecorder.today/2`)."
  @spec today(t()) :: {:ok, map()} | :error
  def today(stops), do: PerformanceRecorder.today(stops.today, stops.now)

  @doc "The Cards merged on each full day of the last month (`StateKeeper.PerformanceRecorder.cards_per_day/1`)."
  @spec cards_per_day(t()) :: {:ok, [map()]} | :error
  def cards_per_day(stops), do: PerformanceRecorder.cards_per_day(stops.now)

  @doc "The saved measures of `period`, or of the newest week for nil (`StateKeeper.PerformanceRecorder`)."
  defdelegate measures(period), to: PerformanceRecorder

  @doc "The time of the last Clock Fact, in Unix seconds, for `StateKeeper.now/0` (conductor#126)."
  @spec now(t()) :: integer()
  def now(%{now: now}), do: DateTime.to_unix(now)

  @doc """
  Keeps the last failed Deploy of a `DeployFailed` Fact, for the TechLead's to-do list (conductor#213), and records it
  for the change failure rate (conductor#671; `StateKeeper.PerformanceRecorder.record_failed_deploy/2`).
  """
  @spec keep_deploy_failed(t(), %{required(:log_tail) => term()}) :: t()
  def keep_deploy_failed(stops, fact) do
    _logged = PerformanceRecorder.record_failed_deploy(fact, stops.now)
    %{stops | deploy_failed: fact}
  end

  @doc "Counts the end of one read of a pull Sensor, a `SensorRead` Fact (conductor#205)."
  @spec keep_sensor_read(t(), %{required(:sensor) => atom(), required(:result) => atom()}) :: t()
  def keep_sensor_read(stops, fact),
    do: %{stops | sensors: ToDoRecorder.put_read(stops.sensors, fact)}

  @doc "Keeps the comments of the unsigned comments Fact of a Card, for the TechLead's to-do list (conductor#760)."
  @spec keep_unsigned(t(), %{required(:card) => binary(), required(:unsigned) => [pos_integer()]}) ::
          t()
  def keep_unsigned(stops, %{card: card, unsigned: ids}),
    do: put_in(stops.unsigned[card], ids)

  @doc """
  Keeps the state of each capacity signal of `fact`, a `CapacityRead` Fact, and gives the Event of the read, for the
  StateKeeper to publish (`Conductor.Core.Capacity.Crossings.put/2`, conductor#669).
  """
  @spec keep_capacity(t(), %{required(:signals) => list()}) :: {t(), [struct()]}
  def keep_capacity(stops, fact) do
    {capacity, events} = ToDoRecorder.put_capacity(stops.capacity, fact)
    {%{stops | capacity: capacity}, events}
  end

  @doc """
  Keeps the runs of `fact`, a `CiJobs` Fact, at the time of the last Clock Fact, and gives the Event of the read, for the
  StateKeeper to publish (`StateKeeper.CiRecorder.put/3`, conductor#670).
  """
  @spec keep_ci(t(), %{required(:ci_runs) => list()}) :: {t(), [struct()]}
  def keep_ci(stops, fact) do
    {ci, events} = ToDoRecorder.put_ci(stops.ci, fact, stops.now)
    {%{stops | ci: ci}, events}
  end

  @doc """
  Keeps the newest commits of master of a `MasterCI` Fact, for the TechLead's to-do list and for Deploy (conductor#777).
  """
  @spec keep_master(t(), %{required(:repo) => binary(), required(:master_commits) => [map()]}) ::
          t()
  def keep_master(stops, %{repo: repo, master_commits: commits}),
    do: put_in(stops.masters[repo], commits)

  @doc "What the CI Sensor must know before a read (`StateKeeper.CiRecorder.held/2`, conductor#670)."
  @spec ci_held(t()) :: map()
  def ci_held(stops), do: ToDoRecorder.ci_held(stops.ci, stops.now)

  @doc "The last 24 hours of CI, with the time of the last Clock Fact (`StateKeeper.CiRecorder.hours/2`, conductor#732)."
  @spec ci_hours(t()) :: {:ok, map()}
  def ci_hours(stops), do: {:ok, ToDoRecorder.ci_hours(stops.ci, stops.now)}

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

  In the same call it gives each new column of the run as a `Column` Fact (`Conductor.Core.CommandResults`,
  conductor#491), also when the write fails, for the StateKeeper to put. The Stops read the other results of the run
  from the job queue (conductor#545).
  """
  @spec log_action(t(), action()) :: {:ok | :error, t(), [CommandResults.result()]}
  def log_action(stops, action) do
    columns = for %{column: _column} = column <- CommandResults.of(action), do: column
    {result, stops} = write_action(stops, action)
    {result, stops, columns}
  end

  defp write_action(%{now: nil} = stops, _action), do: {:error, stops}

  defp write_action(%{now: now} = stops, action),
    do:
      {ActionTable.write(action, now),
       %{stops | to_do: ToDoRecorder.typed(stops.to_do, action, now)}}

  @doc "The Action log of `card`, oldest first, read through `StateKeeper.ActionTable`; `:error` when the read fails."
  defdelegate actions_of(card), to: ActionTable, as: :of_card

  @doc "Adds one to the count of each rule of `rules`, for the next Clock Fact (`StateKeeper.ScoreRecorder`)."
  @spec count_refusals(t(), binary(), [binary()], atom()) :: t()
  def count_refusals(stops, hook, rules, role),
    do: %{stops | refusals: ScoreRecorder.count_refusals(stops.refusals, hook, rules, role)}

  @doc "The counts of the refusals of the last `days` days at the last Clock Fact (`StateKeeper.ScoreRecorder`)."
  @spec refusals(t(), pos_integer()) :: {:ok, map()} | :error
  def refusals(stops, days), do: ScoreRecorder.refusals(stops.now, days)

  @typedoc "One hook of an AI session, an `EngineerHook` Fact (conductor#121)."
  @type hook :: struct()

  @doc """
  Records `hook` in the state of its session (`StateKeeper.SessionStates.record/2`) at the time of the last Clock
  Fact, and gives it with its time and its number. Before the first Clock Fact, nothing is recorded (`:no_time`), and
  no late hook of an older session is (`:late`, `StateKeeper.SessionIds`, conductor#764).
  """
  @spec record_hook(t(), hook()) :: {t(), hook() | :no_time | :late}
  def record_hook(%{now: nil} = stops, _hook), do: {stops, :no_time}

  def record_hook(stops, hook) do
    {sessions, hook} = SessionStates.record(sessions(stops), %{hook | at: stops.now})
    {put_sessions(stops, sessions), hook}
  end

  @doc "Removes the state of the session of `card`, whose session ended (a `SessionEnd` Fact, conductor#121)."
  @spec forget_session(t(), binary()) :: t()
  def forget_session(stops, card),
    do: put_sessions(stops, SessionStates.forget(sessions(stops), card, stops.now))

  defp sessions(stops), do: {stops.sessions, stops.session_ids}

  defp put_sessions(stops, {sessions, ids}),
    do: %{stops | sessions: sessions, session_ids: ids}

  @doc "The state of the session of `card` from its hooks (`StateKeeper.SessionStates`), or nil."
  @spec session(t(), binary()) :: map() | nil
  def session(stops, card), do: stops.sessions[card]

  @doc "The TechLead's last reply while it is between turns (`StateKeeper.SessionStates.last_reply/1`), or nil."
  @spec last_reply(t()) :: binary() | nil
  def last_reply(stops), do: SessionStates.last_reply(stops.sessions)

  # The running Engineers `engineers`, each with the state of its session (`StateKeeper.SessionStates`).
  defp with_states(stops, engineers), do: SessionStates.with_states(stops.sessions, engineers)

  @doc """
  Keeps the Engineers of an `Engineers` Fact, for the next Clock Fact, with the time of the last Clock Fact, and removes
  the state of each session that no longer runs. It hands the state of the TechLead's running session to
  `StateKeeper.ToDoRecorder` (conductor#275).
  """
  @spec keep_engineers(t(), %{required(:engineers) => list(), optional(:tech_lead) => term()}) ::
          t()
  def keep_engineers(stops, %{engineers: engineers} = fact) do
    {sessions, tech_lead} = SessionStates.keep_running(sessions(stops), fact, stops.now)

    %{
      put_sessions(stops, sessions)
      | engineers: engineers,
        to_do: ToDoRecorder.line(stops.to_do, tech_lead),
        engineers_at: stops.now
    }
  end

  @doc """
  Marks that a `BuildOrder` Fact came since the start (conductor#545): the Board Sensor read each Card of the Board, so
  the daily delete of the Action log knows the open Cards, and the TechLead's list holds each comment with no valid
  signature again (conductor#760).
  """
  @spec keep_order(t()) :: t()
  def keep_order(stops),
    do: %{stops | ordered?: true, to_do: ToDoRecorder.board_read(stops.to_do)}

  @doc """
  At a `Clock` Fact, writes the changes to the Stops at its time of each Card that `cards` (the StateKeeper's Cards)
  holds, that an Engineer runs on, or that has an open Stop, then deletes the old Stops once a day. Then records the
  Score rows that wait, and runs the weekly pass (`StateKeeper.ScoreRecorder.update/3`). `queue` is the newest
  `BuildQueue` Event of the StateKeeper (nil before the first one): each Card it holds waits its turn for an Engineer
  (conductor#359), and each Card of its merge queue with Cards ahead waits its turn to merge (conductor#548). Gives the
  `StopChanged` Events of the Clock Fact, then the Events of the TechLead's list
  (`StateKeeper.ToDoRecorder.clock/3`), for the StateKeeper to publish. The daily delete waits for the first
  `BuildOrder` Fact after the start (conductor#545).
  """
  @spec update(
          t(),
          %{required(:now) => DateTime.t()},
          map(),
          %{
            required(:waiting) => [binary()],
            optional(:merging) => [BuildQueue.repo()]
          }
          | nil
        ) ::
          {t(), [StopWrites.event() | ToDoRecorder.event()]}
  def update(stops, %{now: now}, cards, queue) do
    stops = %{
      stops
      | booted_at: stops.booted_at || now,
        unsigned: of_open(stops.unsigned, open(cards))
    }

    engineers = by_card(with_states(stops, stops.engineers))
    times = times(stops, queue)

    events = StopWrites.record(cards, engineers, times, now)
    {events, shown} = StopWrites.once(events, stops.shown)
    {to_do, to_do_events} = ToDoRecorder.clock(stops.to_do, stops, now)

    {%{
       stops
       | cleaned_on: clean(stops, now, cards),
         shown: shown,
         now: now,
         scores: ScoreRecorder.update(stops.scores, now, cards),
         refusals: ScoreRecorder.save_refusals(stops.refusals, now),
         to_do: to_do
     }, events ++ to_do_events}
  end

  @doc """
  `events` with the title of its Card in each alert of a Delay, for the subject of the Owner's email (conductor#782):
  from `dependencies`, the newest `Dependencies` Fact or nil, or the Facts of the Card in `cards`. nil when neither
  names it.
  """
  @spec titled([StopWrites.event() | ToDoRecorder.event()], map(), map() | nil) ::
          [StopWrites.event() | ToDoRecorder.event()]
  def titled(events, cards, dependencies) do
    for event <- events do
      case event do
        %{change: :delayed, card: card} ->
          title = PerformanceRecorder.title(card, get_in(cards, [card, :facts]), dependencies)
          %{event | title: title}

        _other ->
          event
      end
    end
  end

  # The comments with no valid signature of the open Cards only (conductor#760).
  defp of_open(unsigned, open),
    do: for({card, ids} <- unsigned, card in open, into: %{}, do: {card, ids})

  # What the helper gives the view of each Card at a Clock Fact, besides the Facts, the Engineers and the tables
  # (`StateKeeper.StopView.known/3`): the time of the newest `Engineers` Fact, the first Clock Fact since the start
  # (conductor#649), the newest today `MeasureInputs` Fact,
  # and what `queue`, the newest `BuildQueue` Event or nil, tells of each Card. It holds no result of a Command, so a
  # restart gives the same view once the Sensors read the same Facts (conductor#545).
  defp times(stops, queue),
    do:
      with_queue(
        %{engineers_at: stops.engineers_at, booted_at: stops.booted_at, today: stops.today},
        queue
      )

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`, through `StateKeeper.ToDoRecorder`): the unreachable Sensors
  (conductor#205), the last failed Deploy (conductor#213), the capacity signals (conductor#669) and the comments with no
  valid signature (conductor#760) first, then the open Stops at the time of the last Clock Fact, none before the first
  one. The Owner's list ends with each Wait that the TechLead did not see in time
  (`not-acknowledged`, conductor#275). `:error` when the read fails.
  """
  @spec to_do(t(), ToDoRecorder.role()) :: {:ok, [ToDoRecorder.item() | map()]} | :error
  def to_do(stops, role) do
    with {:ok, items} <- ToDoRecorder.to_do(stops, role),
         do: {:ok, items ++ not_acknowledged(stops, role)}
  end

  defp not_acknowledged(stops, :owner), do: ToDoRecorder.owner_items(stops.to_do, stops.now)
  defp not_acknowledged(_stops, _role), do: []

  # `times` with what the newest Build queue tells the Stops: the Cards that it holds, and the place of each Card in the
  # merge queue and in the build queue (conductor#575).
  defp with_queue(times, queue),
    do:
      for(
        {key, value} <- times,
        into: %{
          waiting: waiting(queue),
          queued: queued(queue),
          places: places(queue),
          dying: dying(queue)
        },
        do: {key, value}
      )

  # The Cards whose Engineer keeps dying, from the newest Build queue (conductor#654); none before the first one.
  defp dying(%{dying: dying}), do: dying
  defp dying(_queue), do: []

  # The Cards that the newest Build queue holds: unknown before the first one (conductor#491).
  defp waiting(%{waiting: waiting}), do: waiting
  defp waiting(nil), do: :unknown

  # The count of the Cards ahead of each Card in the merge queue of its repo (conductor#548), 0 for the head of an
  # order, so each Card that the merge queue holds has a place (conductor#600); none before the first Build queue.
  defp queued(%{merging: merging}) do
    ahead = BuildQueue.ahead(merging)

    for %{order: order} <- merging,
        %{card: card} <- order,
        into: %{},
        do: {card, ahead[card] || 0}
  end

  defp queued(_queue), do: %{}

  # The count of the Cards ahead of each Card in the build queue (conductor#575); none before the first Build queue.
  defp places(%{waiting: waiting}), do: BuildQueue.places(waiting)
  defp places(_queue), do: %{}

  defp by_card(engineers),
    do: for(engineer <- engineers, into: %{}, do: {engineer.card, engineer})

  # Deletes the Stops that ended more than 56 days before `now`, the counts of the refusals older than 56 days
  # (conductor#761), and the old Action log (conductor#59), once a day: it
  # returns the day of the last delete that worked, so a failed delete runs again at the next Clock Fact. It waits for
  # the first BuildOrder Fact after the start, which tells the open Cards (conductor#545).
  defp clean(%{ordered?: false, cleaned_on: cleaned_on}, _now, _cards), do: cleaned_on

  defp clean(%{cleaned_on: cleaned_on}, now, cards) do
    today = DateTime.to_date(now)

    cond do
      cleaned_on == today -> today
      deleted?(now, open(cards)) -> today
      true -> cleaned_on
    end
  end

  defp deleted?(now, open) do
    oldest = DateTime.add(now, -@keep_days, :day)
    stops = StopTable.delete_ended_before(oldest)
    refusals = ScoreRecorder.delete_refusals(oldest)
    actions = ActionTable.delete_old(open, DateTime.add(now, -@keep_log_days, :day))
    stops == :ok and refusals == :ok and actions == :ok
  end

  # The open Cards of `cards`, the StateKeeper's Cards: each one that is not Done.
  defp open(cards),
    do: for({card, %{walk: walk}} <- cards, not match?(%{stage: :done}, walk), do: card)
end
