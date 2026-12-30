defmodule Conductor.Runtime.StateKeeper do
  @moduledoc """
  Records every Fact of each Card and calculates its Stage (guides/architecture/loop-and-state.md, section 4). After
  each Fact, it publishes on the EventBus the Events that `Conductor.Core.Events.of_update/5` gives. When a Fact changes
  the walk of a Card's Transitions, that is one `CardChanged` Event.
  It changes nothing in the OutsideWorld (guides/architecture/boundary.md, rule 6).

  From each `PullRequest` Fact it records the `FailedCommits` of the Card: the commits on which CI failed, as the GitHost
  read them from the commit statuses on Gitea (conductor#544). When CI fails on a new commit, it publishes the Event
  too, with no change of the walk, so the CommandPicker can pick the FreshStart (conductor#33).

  When a Fact changes an input that the Owner approved with the move into Build, it publishes one `InputChanged`
  Event for each new change (`Conductor.Core.Approval`, conductor#84). The Card goes on: the change does not stop it.

  When the walk of a Card with a pull request ran Checks whose results or commit changed, it publishes one `ChecksRan`
  Event, from which the CommandPicker picks the post of each result on the pull request (conductor#54).

  It keeps the saved result of each Check of a Card in memory, with the fingerprint of the Facts the Check
  read, and reuses it while that fingerprint stays the same (conductor#71). A restart runs each Check again.

  It takes the Owner's or the TechLead's request to run one Check of a Card again (`run_again/3`, conductor#204) as a
  `RunAgain` Fact of the Card: the walk drops the saved result of that Check and runs it again, and when the Check
  stops the Card, the new walk names the request, so it publishes `CardChanged` and then `CheckRanAgain`, from which
  the EventBus hands the fix to ObanUniqueJob once more. It answers what the request did (`RunAgain.answer/4`,
  conductor#473), and keeps no request for a Check that the walk does not reach. The fix job names the request, so the
  job queue holds it: when a Fact names a Card that the StateKeeper does not hold, it puts the `RunAgain` Fact of each
  request of the Card's stored jobs first (`StateKeeper.CardTable.requests/1`, conductor#545). So a restart keeps each
  request.

  It keeps the Comments that each Card's Engineer has not answered as the Card's `:unanswered` Fact
  (`Conductor.Core.Facts.Unanswered`, conductor#696): from a new Comment, the run of its notice, the end of the Engineer's
  turn and each `Engineers` Fact. After a restart it rebuilds the Fact from the job queue and the saved session state.

  It starts with no Card, and keeps no copy of a Card's Facts (conductor#545): after a start the Sensors read each Card
  from Gitea, and the first walk of each Card publishes its `CardChanged`. ObanUniqueJob drops each Command that ran
  already, so a restart repeats no Command. The order of sources is the Owner's: the Card on Gitea, then the job queue,
  then memory only for what neither holds (guides/architecture/loop-and-state.md). When a Card steps into Done, its
  helper `StateKeeper.CardTable` has `ObanUniqueJob.Remover` delete the Card's jobs that ran. The Commands that Done
  picks run after that, so at each `Engineers` Fact its helper `StateKeeper.CardMarks` deletes the jobs that ran of
  each Done Card that published an Event, until no job of the Card waits (conductor#196).

  It also records the Facts of an Account: each grant of the Owner (the `grants` table) and each use of a grant (the
  `grant_uses` table), and ends a grant at the first of its four ends: its count, its time limit, the Owner's withdraw,
  or its Card's Done (guides/architecture/tool-policy.md, section 4; conductor#72). Each call that needs the time
  takes it from the caller, which reads it with `now/0`, the time of the last `Clock` Fact (conductor#126).

  It gives the TechLead's last reply while the TechLead is between turns (`last_reply/0`, conductor#461): the text of
  the `EngineerHook` Fact of its `Stop`, which its helper `StateKeeper.SessionStates` keeps and saves. The Owner's "yes"
  grants the move that the last line of that reply asks about. The next prompt starts a turn and ends the reply, so an
  old offer never turns a later "yes" into a grant, and a restart keeps the reply, as it keeps each session state.

  It keeps the newest `Dependencies` Fact, the dependencies of the open Cards, in memory only, and publishes a
  `DependenciesChanged` Event when a new one differs from it (conductor#73). After a restart the first one publishes the
  Event again; the CommandPicker picks no Command when the graph file on master holds the graph already. It keeps the
  `read` of that Fact apart, in memory only, for the next read of the GitHost Sensor (`dependencies_read/0`,
  conductor#797).

  It records the Stops of each Card in the `stops` table, through its helper `StateKeeper.StopRecorder` (conductor#53;
  docs/decisions/0026-record-stops-before-checks.md). It keeps the newest `Engineers` Fact, and at each `Clock` Fact
  the helper writes the Stops at that time. The StateKeeper replies to the `Clock` Fact first and writes the Stops
  after the reply, so the Clock's loop does not wait for the writes. A later call waits in the StateKeeper's queue until
  the writes end, so a read of the Stops sees them; so the writes of one Clock Fact must end within 1 second, the
  Clock's interval, plus the 5-second call timeout (docs/decisions/0026-record-stops-before-checks.md, item 4). A Stop
  puts nothing in the Facts of a Card. After the writes it publishes the `StopChanged` Events that the helper gives
  (conductor#83): a Stop that shows, a Stop that became a Delay, and the end of either. From a Delay the CommandPicker
  picks the Command that alerts the Owner, and the Progress page loads its state again at each one (conductor#182). It also serves the to-do list of each Role (`to_do/1`), from the open
  Stops and the time of the last Clock Fact. It also keeps the newest `DeployFailed` Fact, the last failed Deploy of
  Conductor, in memory only, through the helper, which puts it first on the TechLead's list (conductor#213). The check
  of Deploy sends it at each of its passes, so after a restart the next pass gives it again. From each `SensorRead`
  Fact the helper counts the failed reads in a row of each pull Sensor, in memory only, and puts each Sensor with two
  or more first on the Owner's list, as unreachable (conductor#205). From each `CapacityRead` Fact the helper keeps the
  state of each capacity signal, in memory only, for the TechLead's list, and gives the `CapacityChanged` Event of a list
  that changed (conductor#669). From each `CiJobs` Fact the helper keeps the runs of CI of
  the last 7 days, in memory only, and the state of each signal of CI in the same way (conductor#670).

  It keeps the newest unsigned comments Fact of each Card, in memory only, through the same helper, which puts each
  comment on the TechLead's list (conductor#760).

  It keeps the newest `ReviewScores` Fact of each Card, in memory only, and at the next `Clock` Fact records its Score
  rows at that time (conductor#210): its helper `StateKeeper.StopRecorder` keeps the Fact, as it keeps each Fact that
  waits for a `Clock` Fact, and hands it to `StateKeeper.ScoreRecorder`. Then that helper runs the weekly pass: at the first `Clock` Fact of a week it saves the TechLead's refactor list of the week before, once
  (`Conductor.Core.RefactorList`). It serves the newest list (`refactor_list/0`). The pass publishes no Event, so no
  Command runs for it.

  From each `Engineers` Fact it also marks, for each Card it keeps, whether the Card's Engineer runs, in memory only
  (conductor#58). When the work of a Card ends (`Conductor.Core.Work.over/2`: Done, off the Board, or its issue
  closed), it publishes a `WorkEnded` Event (`Conductor.Core.Events.of_ending/4`), from which the CommandPicker picks
  the Stop Command. At each `Engineers` Fact it publishes the Event again for each running Engineer of a Card whose work
  is over (`of_running/4`, conductor#464). A Card it does not keep gets none: the Board Sensor reads it from Gitea
  first, as `cards_in/1` names it (conductor#541). So an end that Conductor missed, while it
  was down or a Sensor failed, still stops the Engineer at the next Poller pass; ObanUniqueJob drops the repeat.

  At each `Engineers` Fact it also publishes an `EngineerEnded` Event for each Card in Build or Review whose work goes
  on, when no Engineer of the Card runs and no Command of it is in flight (its helper `StateKeeper.CardMarks`), from
  which the CommandPicker picks the removal of the `Building` label (conductor#202, conductor#538). It is a level, not a
  change, so an Engineer that ended while Conductor was down loses its label at the first Poller pass after the start.

  From each `Engineers` Fact it also marks whether the TechLead's session runs, in memory only (conductor#291). When a
  Fact first says that the session is missing, it publishes a `TechLeadMissing` Event, from which the CommandPicker
  picks `StartTechLead`. After a restart the TechLead is not marked, so the first Fact that finds no session publishes
  the Event; a Fact that finds it running publishes none, so a restart of Conductor never starts a second TechLead.

  It records the end of each Engineer session, a `SessionEnd` Fact of its Card, in the `session_ends` table, through
  its helper `StateKeeper.CardTable` (conductor#117). The Fact changes no walk and publishes no Event; it removes the
  state of the session from its hooks.

  It records each hook of an AI session that the EngineerState Sensor sends, an `EngineerHook` Fact (`record_hook/1`,
  conductor#121), through its helper `StateKeeper.StopRecorder`: the hook gets the next sequence number of its session,
  and the helper keeps the state of the session (`Conductor.Core.EngineerState`). The Fact changes no walk and
  publishes no Event: at the next Clock Fact the state goes into the view of the Card's Stops. The StateKeeper makes
  the table of `Conductor.Turns` at its start, and its helper writes there whether each session is between turns, so
  the Commands read it.

  It keeps the Action log of each Card in the `actions` table (conductor#59). ObanUniqueJob writes one entry after each
  run of a Command (`log_action/1`), and the Owner and the TechLead read the log of one Card (`actions_of/1`). Its
  helper `StateKeeper.StopRecorder` writes each entry at the time of the last `Clock` Fact, none before the first one.
  The log of an open Card stays whole; in its daily delete the helper deletes the log of each Card that is not open 30
  days after its newest entry, and each entry of a key that is not a Card when it is 30 days old.

  It counts each refusal and each warning of a session by its rule, in the `refusals` table (conductor#761). A route of
  the API hands it the rules and goes on (`count_refusals/3`), so no hook waits for a count. Its helper
  `StateKeeper.StopRecorder` saves the counts at the next `Clock` Fact, with the Stops, and the TechLead reads them
  (`refusals/1`).

  The result of each run is a Fact of its Card at once (conductor#491; `Conductor.Core.CommandResults`), so no column
  waits for the next read of a Sensor: a move or a put in Draft gives the Card's `Column` Fact, which the `card` query
  reads. The Stops read the merge and the ask to end the session from the job queue (conductor#545).

  It follows the TechLead's to-do list in the TechLead's session through its helper `StateKeeper.StopRecorder`
  (conductor#275): at a Clock Fact at which the list changed and the TechLead is between turns, it publishes a
  `ToDoChanged` Event, from which the CommandPicker picks `TellTechLead`. It records each list that the TechLead read
  in the Action log of the key `tech-lead`, and publishes one `StopChanged` Event (`:not_acknowledged`) for the
  items that the TechLead did not see in time (conductor#782). It keeps what it knows in memory only.

  It serves what the Progress page shows and only it knows (conductor#182), through its helper
  `StateKeeper.StopRecorder` and that helper's `StateKeeper.ProgressView`: the lane of each active Engineer (`lanes/0`), the roadmap graph of the newest
  `Dependencies` Fact (`roadmap/0`), and today's Performance measures by the hour (`today/0`, conductor#581).
  A Measures Sensor read with a new today Fact publishes one `MeasuresChanged` Event, so the page loads again
  (conductor#582).

  It gives the Engineers their turns (conductor#203): it keeps the Cards of the Build column in Board order, in memory
  only. Only the newest `BuildOrder` Fact sets it (conductor#525): a Card that a webhook reads into Build waits for the
  next board reconcile, which puts it at its place on the Board. At each `Engineers` Fact, each `BuildOrder` Fact, and each Fact that steps a Card's walk into
  Build, its helper `StateKeeper.EngineerQueue` (through `StateKeeper.CardMarks`) reads
  the Settings that the Owner saved in the `settings` table, moves the Engineer limit by the change failure rate once
  for each week, and publishes the `BuildQueue` Event, from which the CommandPicker picks the start of the Engineer of
  each top waiting Card while fewer Engineers than the limit run. A move of the limit publishes one `LimitChanged`
  Event. It keeps what the newest `Engineers` Fact saw, so a start that ran after it counts as running. The Owner saves
  the Settings through the API (`save_settings/1`), and the Controls page reads them (`controls/0`).
  """

  use GenServer

  alias Conductor.Core.Events
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Lifecycle
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper.CardMarks
  alias Conductor.Runtime.StateKeeper.CardTable
  alias Conductor.Runtime.StateKeeper.Grants
  alias Conductor.Runtime.StateKeeper.StopRecorder

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_arg), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc """
  The Board column of `card` that the last `Column` Fact named: nil for a Card that the Board Sensor read in no column,
  and `:unknown` while no `Column` Fact of the Card came since the start (conductor#649), as `Conductor.Core.Work.over/2`
  reads it. The Authenticator reads it: an Engineer token holds only while its Card is in Build or Review
  (conductor#97), and an unknown column answers "retry".
  """
  @spec column(binary()) :: binary() | nil | :unknown
  def column(card), do: GenServer.call(__MODULE__, {:column, card})

  @doc """
  The room for a restart of the Engineer of `card` under the Engineer limit (conductor#672;
  `StateKeeper.EngineerQueue.room/3`): `:ok`, `{:full, limit, place}` with the place of `card` in the Build queue or
  nil, or `:error` when a read failed.
  """
  @spec restart_room(binary()) :: :ok | {:full, pos_integer(), pos_integer() | nil} | :error
  def restart_room(card), do: GenServer.call(__MODULE__, {:restart_room, card})

  @doc """
  The last `Card` Fact of `card`, or nil. The tool policy reads its labels, by name and by id: only the Owner's word
  removes the label `change/irreversible` (conductor#72, conductor#216, conductor#126). The settings of the Card's
  Engineer read its text: a locked file that its Implementation Plan names is no longer denied (conductor#126).
  """
  @spec card(binary()) :: struct() | nil
  def card(card), do: GenServer.call(__MODULE__, {:card, card})

  @doc """
  The last `PullRequest` Fact of `card`, or nil. The GitHost Sensor reads the logs of a red commit once, and takes its
  failed jobs from this Fact at each later read of the same red commit (conductor#674).
  """
  @spec pull_request(binary()) :: struct() | nil
  def pull_request(card), do: GenServer.call(__MODULE__, {:pull_request, card})

  @doc """
  `command` with the Card text and the Epic of its Card, from its Facts (`Conductor.Core.Facts.card_text_and_epic/1`,
  conductor#526): each nil when the StateKeeper holds none. The API puts them into the start and the restart of an
  Engineer, as the CommandPicker puts them into its own, so StartEngineer and RestartEngineer read no Card and no
  milestone from the GitHost.
  """
  @spec with_card_text(%{required(:card) => binary(), optional(atom()) => term()}) :: map()
  def with_card_text(%{card: card} = command),
    do:
      for(
        pair <- GenServer.call(__MODULE__, {:card_text_and_epic, card}),
        into: command,
        do: pair
      )

  @doc """
  The result of the Check `Shipped` of the merged `card` (`Conductor.Core.Lifecycle.shipped/2`, conductor#514). Nil
  before the merge, for a Card it holds no Facts of, and after a restart until the next read of the Card: it keeps the
  results in memory only. `StateKeeper.Stops.shipped/1` gives it to the `card` query with the word of its pill.
  """
  @spec shipped(binary()) :: :pass | :fail | :wait | nil
  def shipped(card), do: GenServer.call(__MODULE__, {:shipped, card})

  @doc """
  The time of the last `Clock` Fact, in Unix seconds (conductor#126). The API reads the time here, not from the Clock
  (guides/architecture/loop-and-state.md). The start sends the first `Clock` Fact before the work that asks
  (`Conductor.Inputs.Sensors.Clock.first_read/0`). Before the first `Clock` Fact, as right after a restart of the
  StateKeeper, the caller raises and the StateKeeper keeps running: a StateKeeper that crashed at each early call
  would restart each time with no time, and use up the restarts of its supervisors (conductor#203).
  """
  @spec now() :: integer()
  def now do
    case GenServer.call(__MODULE__, :now) do
      nil -> raise "the StateKeeper has no Clock Fact yet, so it has no time"
      now -> now
    end
  end

  @doc "Records a new grant with `fields` (`Conductor.Runtime.Storage.Grant`), granted at `at`."
  @spec grant(map(), integer()) :: {:ok, Grants.grant()}
  def grant(fields, at), do: GenServer.call(__MODULE__, {:grant, fields, at})

  @doc """
  The live grants of `account` at `at`, and the grants that ended at `at` because their time limit passed. A grant
  that ends this way ends here, at the first read after its time.
  """
  @spec live_grants(binary(), integer()) :: {[Grants.grant()], [Grants.grant()]}
  def live_grants(account, at), do: GenServer.call(__MODULE__, {:live_grants, account, at})

  @doc """
  Records one use of the live grant `id` at `at` for the tool call `call` (`%{tool: name, command: text}`), and counts
  it. The grant after the use: it ended (`ended_why: "count"`) when no use is left.
  """
  @spec use_grant(integer(), %{tool: binary(), command: binary()}, integer()) :: Grants.grant()
  def use_grant(id, call, at), do: GenServer.call(__MODULE__, {:use_grant, id, call, at})

  @doc "Ends every live grant of `account` at `at`, as the Owner's withdraw, and gives the grants that ended."
  @spec withdraw(binary(), integer()) :: [Grants.grant()]
  def withdraw(account, at), do: GenServer.call(__MODULE__, {:withdraw, account, at})

  @doc """
  The Stops of `card`, the oldest start first, with the open Stop last (conductor#53). The StateKeeper reads them in its
  own process, through its helper `StateKeeper.StopTable`, so the caller never calls `Repo`
  (guides/architecture/boundary.md, rule 11). A failed read gives `{:error, reason}` and never raises or exits: a busy
  SQLite gives `{:error, :read_failed}`, and a StateKeeper that does not answer gives `{:error, {:exit, reason}}`.
  """
  @spec stops_of(binary()) :: {:ok, [StopRecorder.stop()]} | {:error, term()}
  def stops_of(card), do: read_stops({:stops_of, card})

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`), at the time of the last Clock Fact: `[]` before the first one
  (conductor#83). The StateKeeper reads the open Stops in its own process, as `stops_of/1` does, and a failed read
  gives `{:error, reason}`.
  """
  @spec to_do(:owner | :tech_lead) :: {:ok, [map()]} | {:error, term()}
  def to_do(role), do: read_stops({:to_do, role})

  @doc """
  The TechLead's newest weekly refactor list (`Conductor.Core.RefactorList`, conductor#210): its week and its rows,
  the lowest Score first; no week and no rows before the first weekly pass. A failed read gives `{:error, reason}`, as
  `to_do/1` does.
  """
  @spec refactor_list() :: {:ok, %{week: binary() | nil, items: [map()]}} | {:error, term()}
  def refactor_list, do: read_stops(:refactor_list)

  @doc """
  The Punch list of the Stops (`Conductor.Core.PunchList`, conductor#94): each Cause once, with the total time of its
  Stops, its count of Stops and its 3 longest Cards, the most total time first; an open Stop counts to the time of the
  last Clock Fact. A failed read gives `{:error, reason}`, as `stops_of/1` does.
  """
  @spec punch_list() :: {:ok, map()} | {:error, term()}
  def punch_list, do: read_stops(:punch_list)

  @doc """
  The saved Performance measures of `period`, such as `2026-W49` or `2026-12-06`, or of the newest week for nil
  (`Conductor.Core.Measures`, conductor#94). A failed read gives `{:error, reason}`, as `stops_of/1` does.
  """
  @spec measures(binary() | nil) :: {:ok, map()} | {:error, term()}
  def measures(period), do: read_stops({:measures, period})

  @doc """
  Today until the last Clock Fact, then each period whose Performance measures are due and not saved yet, for the
  Measures Sensor (conductor#94, conductor#581). A failed read gives `{:error, reason}`, as `stops_of/1` does.
  """
  @spec measures_due() :: {:ok, [map()]} | {:error, term()}
  def measures_due, do: read_stops(:measures_due)

  @doc """
  What the Controls page shows (conductor#203; `StateKeeper.Settings.controls/1`, through `StateKeeper.CardMarks`):
  the saved Settings, whether the Owner saved any, the last move of the Engineer limit, the change failure rate of the
  newest week, and how many Engineers ran and how many Cards waited at the last `Engineers` Fact. A failed read gives `{:error, reason}`, as
  `stops_of/1` does.
  """
  @spec controls() :: {:ok, map()} | {:error, term()}
  def controls, do: read_stops(:controls)

  @doc """
  Saves `changes`, the new values of runtime Settings by name, such as `%{"max_running_cards" => 2}` (conductor#203).
  Each reader reads them at its next pass, so Conductor does not restart. `{:ok, settings}` with all the Settings after
  the save; `{:error, {:invalid, reasons}}` with one reason for each Setting that may not take its value, and nothing
  saved; or `{:error, :save_failed}`.
  """
  @spec save_settings(map()) :: {:ok, map()} | {:error, {:invalid, map()} | :save_failed}
  def save_settings(changes), do: GenServer.call(__MODULE__, {:save_settings, changes})

  @doc """
  Writes `entry`, one run of a Command, into the Action log of its Card, at the time of the last `Clock` Fact
  (conductor#59): `:ok`, or `:error` when the write fails or no `Clock` Fact came yet. ObanUniqueJob calls it. The
  result of the run changes the Facts of the Card in the same call (conductor#491), and a stopped move into Build gives
  back the grant that it spent (conductor#675).
  """
  @spec log_action(StopRecorder.action()) :: :ok | :error
  def log_action(entry), do: GenServer.call(__MODULE__, {:log_action, entry})

  @doc """
  The Action log of `card`, oldest first (conductor#59). A failed read gives `{:error, reason}`, as `stops_of/1` does.
  """
  @spec actions_of(binary()) :: {:ok, [map()]} | {:error, term()}
  def actions_of(card), do: read_stops({:actions_of, card})

  @doc """
  Adds one to the count of each rule of `rules`, which the hook `hook` refused or warned a session of `role` with
  (conductor#761). It never waits for the StateKeeper, so the answer of a hook waits for no write.
  """
  @spec count_refusals(binary(), [binary()], atom()) :: :ok
  def count_refusals(hook, rules, role),
    do: GenServer.cast(__MODULE__, {:count_refusals, hook, rules, role})

  @doc """
  The count of the refusals of each hook, rule and Role in the last `days` days in UTC, today included, the highest
  count first (conductor#761). It holds each refusal up to the last `Clock` Fact. A failed read gives
  `{:error, reason}`, as `stops_of/1` does, and so does a read before the first `Clock` Fact.
  """
  @spec refusals(pos_integer()) :: {:ok, map()} | {:error, term()}
  def refusals(days), do: read_stops({:refusals, days})

  @doc """
  The lane of each Card in Build or Review whose Engineer runs, at the time of the last Clock Fact (conductor#182;
  `StateKeeper.ProgressView.lanes/4`): its Card, its title, the Cause of its open Stop (nil while it works) and its
  words, whether the Stop became a Delay, and the start of its state and its seconds in it; with the time of the last
  Clock Fact (`now`, nil and no lane before the first one). A failed read gives `{:error, reason}`, as `stops_of/1` does.
  """
  @spec lanes() :: {:ok, %{now: term(), lanes: [StopRecorder.lane()]}} | {:error, term()}
  def lanes, do: read_stops(:lanes)

  @doc """
  The roadmap graph of the newest `Dependencies` Fact, which the StateKeeper keeps in memory only (conductor#182;
  `StateKeeper.ProgressView.roadmap/1`): the milestone with its count, the title of each open Card, and the open Cards
  by how many open Cards each waits on. No milestone and no Card before the first Fact; `read?` tells that state from
  a project with no milestone (conductor#745).
  """
  @spec roadmap() :: {:ok, map()} | {:error, term()}
  def roadmap, do: read_stops(:roadmap)

  @doc """
  What the last read of the dependencies found (the `read` of the newest `Dependencies` Fact, conductor#797), so the
  GitHost Sensor reads only the Cards that changed since. nil before the first Fact.
  """
  @spec dependencies_read() :: {:ok, map() | nil} | {:error, term()}
  def dependencies_read, do: read_stops(:dependencies_read)

  @doc """
  Today's ten Performance measures by the hour, computed at this read (conductor#581; `Conductor.Core.Measures`): the
  Owner's day and each hour from the Owner's midnight to the last Clock Fact, from the newest today `MeasureInputs`
  Fact and the StateKeeper's tables. No hour before the Measures Sensor read today. A failed read gives
  `{:error, reason}`, as `stops_of/1` does.
  """
  @spec today() :: {:ok, map()} | {:error, term()}
  def today, do: read_stops(:today)

  @doc """
  The Cards merged on each full day of the last month, from the saved measures (conductor#733;
  `StateKeeper.PerformanceRecorder.cards_per_day/1`). A failed read gives `{:error, reason}`, as `stops_of/1` does.
  """
  @spec cards_per_day() :: {:ok, [map()]} | {:error, term()}
  def cards_per_day, do: read_stops(:cards_per_day)

  @doc """
  The last 24 hours of CI at the newest read of the CI Sensor, and the time of the last Clock Fact, for the section
  Capacity (conductor#732; `StateKeeper.CiRecorder.hours/2`). A StateKeeper that does not answer gives
  `{:error, reason}`, as in `stops_of/1`.
  """
  @spec ci_hours() :: {:ok, map()} | {:error, term()}
  def ci_hours, do: read_stops(:ci_hours)

  # A read of the `stops` table in the StateKeeper's process: `{:error, :read_failed}` for a failed read, and
  # `{:error, {:exit, reason}}` for a StateKeeper that does not answer.
  defp read_stops(request) do
    case GenServer.call(__MODULE__, request) do
      {:ok, result} -> {:ok, result}
      :error -> {:error, :read_failed}
    end
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  @doc """
  Records `fact`, and publishes a `CardChanged` Event when it changes the walk of its Card. An `Engineers` Fact is
  kept for the Stops, and a `Clock` Fact records the Stops at its time: neither changes a walk.
  """
  @spec update(Facts.fact() | StopRecorder.fact() | CardTable.session_end()) :: :ok
  def update(fact), do: GenServer.call(__MODULE__, {:update, fact})

  @doc """
  Records `hook`, one hook of an AI session that the EngineerState Sensor sends (conductor#121), in the state of its
  session, and gives the Fact with the sequence number that it got: the next one of its session. The StateKeeper is
  one process, so two hooks that arrive at once get two numbers, one after the other, and both count. Each hook gets
  the time of the last `Clock` Fact; before the first one, it records nothing and gives `:no_time`.
  A late hook of an older session of the Card records nothing either, and gives `:late` (conductor#764).
  """
  @spec record_hook(StopRecorder.hook()) :: {:ok, StopRecorder.hook()} | :no_time | :late
  def record_hook(%{session: _session, hook: _name} = hook),
    do: GenServer.call(__MODULE__, {:record_hook, hook})

  @doc """
  Runs the Check named `name`, such as `CodeReviewPassed`, of `card` again, at the request of the Owner or the
  TechLead at `at` (conductor#204): `:ok` when its fix runs, or the Check ran again and passes;
  `{:error, {:not_run, reason}}` when nothing runs, with the reason (conductor#473);
  `{:error, {:unknown_check, names}}` for a name of no Check, with the name of each Check; or
  `{:error, :unknown_card}` for a Card with no Facts. The request is a `RunAgain` Fact of the Card, which the
  StateKeeper keeps only when the walk reaches its Check.
  """
  @spec run_again(binary(), binary(), integer()) ::
          :ok | {:error, :unknown_card | {:not_run, binary()} | {:unknown_check, [binary()]}}
  def run_again(card, name, at) do
    with {:ok, fact} <- RunAgain.new(card, name, at),
         do: GenServer.call(__MODULE__, {:run_again, fact})
  end

  @doc """
  Sets the time to the `now` of `clock`, a `Clock` Fact: the StateKeeper records the Stops of each Card at that time.
  Only the Clock Sensor sets the time; Credo fails the build on any other caller, and on a `Clock` Fact built outside
  the Clock Sensor (`Conductor.Check.OnlyClockUpdatesTime`).
  """
  @spec update_time(%{required(:now) => term()}) :: :ok
  def update_time(%{now: _now} = clock), do: update(clock)

  @doc """
  The text of the TechLead's last reply while its session state is `Stop`, between turns; nil while it works, asks in
  a dialog, or sent no hook (conductor#461). The Owner's "yes" reads the offer from it.
  """
  @spec last_reply() :: binary() | nil
  def last_reply, do: GenServer.call(__MODULE__, :last_reply)

  @doc """
  Every Card that the StateKeeper holds, as the Board names it. `Conductor.Scope.card_of/2` reads the Card of an
  Engineer name with them, so the Card keeps the capitals of its repo (conductor#327).
  """
  @spec cards() :: [binary()]
  def cards, do: GenServer.call(__MODULE__, :cards)

  @doc """
  True once the Board Sensor read the Board since the start: a `BuildOrder` Fact came (conductor#545). Before it,
  `cards/0` lacks the Cards of the Board, so the Engineers Sensor sends no `Engineers` Fact (conductor#689).
  """
  @spec board_read?() :: boolean()
  def board_read?, do: GenServer.call(__MODULE__, :board_read?)

  @doc """
  What the CI Sensor must know before a read (`StateKeeper.CiRecorder.held/2`, conductor#670): the runs of CI that the
  StateKeeper holds, so the read leaves them out.
  """
  @spec ci_held() :: map()
  def ci_held, do: GenServer.call(__MODULE__, :ci_held)

  @doc """
  The newest commits of master of `repo`, the newest first, from its newest `MasterCI` Fact (conductor#777): [] before
  the first one. Deploy takes the newest one whose CI passed.
  """
  @spec master_commits(binary()) :: [map()]
  def master_commits(repo), do: GenServer.call(__MODULE__, {:master_commits, repo})

  @doc """
  The Cards whose last `Column` Fact names one of `columns`, and each Card of the newest `Engineers` Fact or of an open
  Stop that the StateKeeper does not hold. The Board Sensor reads them to see a Card that left those columns
  (conductor#98), the Card of each running Engineer that a start with no Facts of it does not know (conductor#541):
  only that read of Gitea may end the Engineer, and the Card of each open Stop that such a start does not know
  (conductor#542): only that read may end or change the Stop.
  """
  @spec cards_in([binary()]) :: [binary()]
  def cards_in(columns), do: GenServer.call(__MODULE__, {:cards_in, columns})

  @impl true
  def init(nil) do
    {:ok,
     %{
       cards: %{},
       stops: StopRecorder.new(),
       dependencies: nil,
       dependencies_read: nil,
       tech_lead: nil,
       build_order: [],
       turns: CardMarks.new_turns()
     }}
  end

  @impl true
  def handle_call({:column, card}, _from, state) do
    case state.cards[card] do
      %{facts: %{column: column}} -> {:reply, column, state}
      _unread -> {:reply, :unknown, state}
    end
  end

  def handle_call({:card, card}, _from, state),
    do: {:reply, get_in(state.cards, [card, :facts, :card]), state}

  def handle_call({:pull_request, card}, _from, state),
    do: {:reply, get_in(state.cards, [card, :facts, :pull_request]), state}

  def handle_call({:card_text_and_epic, card}, _from, state),
    do: {:reply, Facts.card_text_and_epic(get_in(state.cards, [card, :facts]) || %{}), state}

  def handle_call({:shipped, card}, _from, state) do
    case state.cards do
      %{^card => %{facts: facts, results: results}} ->
        {:reply, Lifecycle.shipped(facts, results), state}

      _none ->
        {:reply, nil, state}
    end
  end

  def handle_call(:now, _from, state), do: {:reply, clock(state.stops), state}

  def handle_call({:grant, fields, at}, _from, state),
    do: {:reply, Grants.grant(fields, at), state}

  def handle_call({:live_grants, account, at}, _from, state),
    do: {:reply, Grants.live(account, at), state}

  def handle_call({:use_grant, id, call, at}, _from, state),
    do: {:reply, Grants.use(id, call, at), state}

  def handle_call({:withdraw, account, at}, _from, state),
    do: {:reply, Grants.withdraw(account, at), state}

  # A request to run a Check of a Card again (conductor#204): only a Card with Facts has a Check to run. The walk with
  # the request first tells what it does (conductor#473): a request for a Check that the walk does not reach changes
  # nothing.
  def handle_call({:run_again, %{card: card} = fact}, _from, %{cards: cards} = state) do
    case cards do
      %{^card => entry} ->
        case run_again_answer(card, entry, fact) do
          {:not_reached, reason} -> {:reply, {:error, {:not_run, reason}}, state}
          :ran -> {:reply, :ok, %{state | cards: put_fact(cards, fact)}}
          not_run -> {:reply, {:error, not_run}, %{state | cards: put_fact(cards, fact)}}
        end

      _none ->
        {:reply, {:error, :unknown_card}, state}
    end
  end

  def handle_call(:last_reply, _from, state),
    do: {:reply, StopRecorder.last_reply(state.stops), state}

  def handle_call(:cards, _from, state),
    do: {:reply, for({card, _entry} <- state.cards, do: card), state}

  def handle_call(:ci_held, _from, state), do: {:reply, StopRecorder.ci_held(state.stops), state}

  def handle_call({:master_commits, repo}, _from, state),
    do: {:reply, state.stops.masters[repo] || [], state}

  def handle_call(:board_read?, _from, state), do: {:reply, state.stops.ordered?, state}

  def handle_call({:cards_in, columns}, _from, state),
    do:
      {:reply,
       for({card, %{facts: %{column: column}}} <- state.cards, column in columns, do: card) ++
         unheld_engineers(state) ++ unheld_stops(state), state}

  # The end of an Engineer session: a Fact of its Card, in a table of its own, so it changes no walk (conductor#117).
  # It names the Fact by its field `exit_code`, which no other Fact has.
  # The session ended, so its state from its hooks goes (conductor#121).
  def handle_call({:update, %{exit_code: _code} = fact}, _from, state),
    do:
      {:reply, CardTable.record_session_end(fact),
       %{state | stops: StopRecorder.forget_session(state.stops, fact.card)}}

  # One hook of an AI session: no Fact of a walk (conductor#121).
  def handle_call({:record_hook, hook}, _from, state) do
    case StopRecorder.record_hook(state.stops, hook) do
      {stops, none} when none in [:no_time, :late] -> {:reply, none, %{state | stops: stops}}
      {stops, hook} -> {:reply, {:ok, hook}, turn_ended(%{state | stops: stops}, hook)}
    end
  end

  # The Score rows of a Card's code reviews: no Fact of its walk. They wait for the next Clock Fact (conductor#210). It
  # names the Fact by its field `scores`, which no other Fact has.
  def handle_call({:update, %{card: _card, scores: _scores} = fact}, _from, state),
    do: {:reply, :ok, %{state | stops: StopRecorder.keep_scores(state.stops, fact)}}

  # The comments of a Card that hold a marker with no valid signature: no Fact of its walk (conductor#760). It names the
  # Fact by its field `unsigned`, which no other Fact has.
  def handle_call({:update, %{card: _card, unsigned: _ids} = fact}, _from, state),
    do: {:reply, :ok, %{state | stops: StopRecorder.keep_unsigned(state.stops, fact)}}

  # What the Measures Sensor read of one period: a Fact of no one Card (conductor#94). The StateKeeper saves the
  # Performance measures of a due period, and keeps the Fact of today in memory (conductor#581). It names the Fact by
  # its field `owner_messages`, which no other Fact has. A new today Fact publishes its Event (conductor#582).
  def handle_call({:update, %{owner_messages: _messages} = fact}, _from, state) do
    {result, stops, events} = StopRecorder.record_measures(state.stops, fact)
    publish_all(events)
    {:reply, result, %{state | stops: stops}}
  end

  # A new Comment is unanswered before the Card's Facts hold it, so no walk merges ahead of it (conductor#696). It names
  # the Fact by its field `comments`, which no other Fact has.
  def handle_call({:update, %{card: card, comments: _comments} = fact}, _from, state) do
    arrived = CardTable.arrived(state.cards[card], fact)

    {:reply, :ok,
     for(new <- arrived ++ [fact], reduce: state, do: (state -> card_fact(state, new)))}
  end

  # A Column Fact also keeps the Board order of the Build column between two reconciles (conductor#203).
  # It names the Fact by its field `column`, which no other Fact has.
  def handle_call({:update, %{card: _card} = fact}, _from, state),
    do: {:reply, :ok, card_fact(state, fact)}

  # The Cards of the Build column in Board order: a Fact of no one Card (conductor#203). It names the Fact by its field
  # `order`, which no other Fact has. The Engineers get their turns in the new order at once.
  def handle_call({:update, %{order: order}}, _from, state),
    do:
      {:reply, :ok,
       turns(
         %{state | build_order: order, stops: StopRecorder.keep_order(state.stops)},
         state.turns.seen
       )}

  # The last failed Deploy of Conductor: a Fact of no one Card, for the TechLead's to-do list (conductor#213) and the
  # change failure rate (conductor#671). It
  # names the Fact by its field `log_tail`, which no other Fact has.
  def handle_call({:update, %{log_tail: _tail} = fact}, _from, state),
    do: {:reply, :ok, %{state | stops: StopRecorder.keep_deploy_failed(state.stops, fact)}}

  # The end of one read of a pull Sensor: a Fact of no one Card, for the Owner's to-do list (conductor#205). It names
  # the Fact by its field `sensor`, which no other Fact has.
  def handle_call({:update, %{sensor: _sensor} = fact}, _from, state),
    do: {:reply, :ok, %{state | stops: StopRecorder.keep_sensor_read(state.stops, fact)}}

  # The capacity signals of the machines: a Fact of no one Card (conductor#669). It names the Fact by its field
  # `signals`, which no other Fact has.
  def handle_call({:update, %{signals: _signals} = fact}, _from, state) do
    {stops, events} = StopRecorder.keep_capacity(state.stops, fact)
    publish_all(events)
    {:reply, :ok, %{state | stops: stops}}
  end

  # The runs of CI: a Fact of no one Card (conductor#670). It names the Fact by its field `ci_runs`, which no other Fact
  # has.
  def handle_call({:update, %{ci_runs: _runs} = fact}, _from, state) do
    {stops, events} = StopRecorder.keep_ci(state.stops, fact)
    publish_all(events)
    {:reply, :ok, %{state | stops: stops}}
  end

  # The newest commits of master of one repo: a Fact of no one Card (conductor#777). It names the Fact by its field
  # `master_commits`, which no other Fact has.
  def handle_call({:update, %{master_commits: _commits} = fact}, _from, state),
    do: {:reply, :ok, %{state | stops: StopRecorder.keep_master(state.stops, fact)}}

  # The dependencies of the open Cards: a Fact of no one Card. A new one publishes its Event (conductor#73).
  # It names the Fact by its field `cards`, which no other Fact has. Its `read` changes at a change of any Card, so it
  # stays out of the Event (conductor#797).
  def handle_call({:update, %{cards: _cards, read: read} = fact}, _from, state) do
    fact = %{fact | read: nil}
    publish_all(Events.of_dependencies(state.dependencies, fact))
    {:reply, :ok, %{state | dependencies: fact, dependencies_read: read}}
  end

  # The time: the StateKeeper replies first, and writes the Stops after the reply (handle_continue/2).
  def handle_call({:update, %{now: _now} = fact}, _from, state),
    do: {:reply, :ok, state, {:continue, {:stops, fact}}}

  # The Engineers: a Fact of no one Card. It marks the Engineer of each Card, and goes to the Stops.
  # Before it marks them, it deletes the jobs that ran of the Done Cards (`CardMarks.delete_ran_jobs/1`).
  # It also marks the TechLead's session, and publishes the Event of a TechLead that went missing (conductor#291).
  # Then it gives the Engineers their turns: the Events of the Engineer limit and of the Build queue (conductor#203).
  def handle_call({:update, %{engineers: engineers} = fact}, _from, state) do
    cards = state.cards |> CardMarks.delete_ran_jobs(fact) |> mark_engineers(fact)
    {tech_lead, events} = CardMarks.mark_tech_lead(state.tech_lead, fact, clock(state.stops))
    publish_all(events)

    state = %{
      state
      | cards: cards,
        stops: StopRecorder.keep_engineers(state.stops, fact),
        tech_lead: tech_lead
    }

    {:reply, :ok, state |> answers_of_running() |> turns(CardMarks.seen(engineers))}
  end

  def handle_call({:restart_room, card}, _from, state),
    do:
      {:reply, CardMarks.restart_room(state.turns.seen, waiting(state.turns.queue), card), state}

  def handle_call(:controls, _from, state),
    do: {:reply, CardMarks.controls(state.turns.queue), state}

  def handle_call({:save_settings, changes}, _from, state),
    do: {:reply, CardMarks.save_settings(changes, state.stops.now), state}

  # The Stops of one Card, the oldest first, for stops_of/1.
  def handle_call({:stops_of, card}, _from, state),
    do: {:reply, StopRecorder.of_card(card), state}

  # One run of a Command, for log_action/1, at the time of the last Clock Fact.
  # A run of tell_tech_lead that typed marks the TechLead's list as typed (conductor#275).
  # The result of the run is a Fact of its Card at once (conductor#491): a new column goes in as a Column Fact, as the
  # Board Sensor's would.
  # A move into Build that the Board refused gives back the grant that it spent (conductor#675).
  def handle_call({:log_action, entry}, _from, state) do
    {result, stops, columns} = StopRecorder.log_action(state.stops, entry)
    :ok = Grants.give_back(entry, clock(state.stops))

    state =
      for column <- columns,
          reduce: %{state | stops: stops},
          do: (state -> card_fact(state, column))

    {:reply, result, unanswered(state, entry.card, &CardTable.ran(&1, entry))}
  end

  # The Action log of one Card, for actions_of/1.
  def handle_call({:actions_of, card}, _from, state),
    do: {:reply, StopRecorder.actions_of(card), state}

  def handle_call({:refusals, days}, _from, state),
    do: {:reply, StopRecorder.refusals(state.stops, days), state}

  # The to-do list of one Role, for to_do/1.
  def handle_call({:to_do, role}, _from, state),
    do: {:reply, StopRecorder.to_do(state.stops, role), state}

  def handle_call(:punch_list, _from, state),
    do: {:reply, StopRecorder.punch_list(state.stops), state}

  def handle_call({:measures, period}, _from, state),
    do: {:reply, StopRecorder.measures(period), state}

  def handle_call(:measures_due, _from, state),
    do: {:reply, StopRecorder.measures_due(state.stops), state}

  # What the Progress page reads (conductor#182).
  def handle_call(:lanes, _from, state),
    do:
      {:reply,
       StopRecorder.lanes(
         state.stops,
         state.cards,
         waiting(state.turns.queue),
         state.dependencies
       ), state}

  def handle_call(:roadmap, _from, state),
    do: {:reply, {:ok, StopRecorder.roadmap(state.dependencies)}, state}

  def handle_call(:dependencies_read, _from, state),
    do: {:reply, {:ok, state.dependencies_read}, state}

  def handle_call(:today, _from, state),
    do: {:reply, StopRecorder.today(state.stops), state}

  def handle_call(:cards_per_day, _from, state),
    do: {:reply, StopRecorder.cards_per_day(state.stops), state}

  def handle_call(:ci_hours, _from, state),
    do: {:reply, StopRecorder.ci_hours(state.stops), state}

  # The newest refactor list, for refactor_list/0.
  def handle_call(:refactor_list, _from, state), do: {:reply, StopRecorder.refactor_list(), state}

  # The Cards of the build queue, the top Card of the Build column first: none before the first Build queue
  # (conductor#575).
  defp waiting(%{waiting: waiting}), do: waiting
  defp waiting(_queue), do: []

  @impl true
  def handle_cast({:count_refusals, hook, rules, role}, state),
    do: {:noreply, %{state | stops: StopRecorder.count_refusals(state.stops, hook, rules, role)}}

  @impl true
  def handle_continue({:stops, fact}, state) do
    {stops, events} = StopRecorder.update(state.stops, fact, state.cards, state.turns.queue)
    events = StopRecorder.titled(events, state.cards, state.dependencies)
    publish_all(events)
    {:noreply, %{state | stops: stops, cards: CardMarks.mark_jobs(state.cards, events)}}
  end

  # Puts `fact` in the Facts of its Card, and publishes the Event when the walk changes, and the Event when the Card's
  # work ends. A Card that steps into Done ends its grants and loses its jobs that ran.
  defp put_fact(cards, fact) do
    entry = cards[fact.card]
    facts = Facts.put(entry.facts, fact)
    {walk, results} = Lifecycle.walk(fact.card, facts, entry.results)

    if facts != entry.facts and done?(walk), do: done(fact.card, entry.walk)

    events =
      publish(fact.card, entry, facts, walk) ++ publish_checks(fact.card, entry, facts, results)

    put_in(cards[fact.card], %{
      entry
      | facts: facts,
        walk: walk,
        results: results,
        jobs?: entry.jobs? or events != []
    })
  end

  # The entry of a Card that the StateKeeper does not hold: its Facts hold the request of each Check that the Card's
  # stored jobs name, which the job queue keeps (conductor#545), and the Comments that its Engineer has not answered,
  # from the notices of the job queue and `session`, the saved state of its session (conductor#696). It has no walk yet,
  # so the first Fact publishes it. Whether its Engineer runs is unknown until the next Engineers Fact.
  defp new_entry(card, session),
    do: %{
      facts:
        for(
          fact <- CardTable.requests(card) ++ CardTable.unanswered(card, session),
          reduce: %{},
          do: (facts -> Facts.put(facts, fact))
        ),
      walk: nil,
      results: %{},
      engineer?: nil,
      jobs?: false,
      read_at: nil,
      known_at: nil
    }

  # What the request `fact` to run a Check of `card` again does, from the walk with it and the Events of that walk, as
  # put_fact/2 would publish them.
  defp run_again_answer(card, entry, fact) do
    facts = Facts.put(entry.facts, fact)
    {walk, results} = Lifecycle.walk(card, facts, entry.results)

    RunAgain.answer(
      fact,
      walk,
      results,
      Events.of_update(card, entry.facts, facts, entry.walk, walk)
    )
  end

  # Puts `fact` in the Facts of its Card. When the Card's walk steps into Build, the Engineers get their turns at once,
  # so a Card of the Board order whose walk a new Fact moves into Build does not wait for the next pass (conductor#203).
  # A Card new to the Build column waits for the next board reconcile (conductor#525).
  defp card_fact(state, %{card: card} = fact) do
    was = get_in(state.cards, [card, :walk])
    entry = state.cards[card] || new_entry(card, StopRecorder.session(state.stops, card))
    state = put_in(state.cards[card], entry)
    state = %{state | cards: state.cards |> put_fact(fact) |> read_at(fact, state.stops.now)}

    if match?(%{stage: :build}, state.cards[card].walk) and not match?(%{stage: :build}, was),
      do: turns(state, state.turns.seen),
      else: state
  end

  # The end of a turn of the main agent answers each Comment that the turn read (conductor#696).
  defp turn_ended(state, %{session: card, hook: "Stop", agent_id: nil}) when is_binary(card),
    do: unanswered(state, card, &CardTable.turn_ended/1)

  defp turn_ended(state, _hook), do: state

  # Each Card with an unanswered Comment learns whether its Engineer runs, from the marks of the newest Engineers Fact.
  defp answers_of_running(state) do
    for {card, %{engineer?: engineer?}} <- state.cards, reduce: state do
      state -> unanswered(state, card, &CardTable.engineer(&1, engineer?))
    end
  end

  # Puts the new `Unanswered` Fact that `step` gives of `card`; nothing for a Card with no unanswered Comment.
  defp unanswered(state, card, step) do
    case state.cards do
      %{^card => %{facts: %{unanswered: fact}}} -> card_fact(state, step.(fact))
      _none -> state
    end
  end

  # A `Card` Fact and a `PullRequest` Fact are reads of the Card by the GitHost Sensor: the Card's entry keeps the time
  # of the last Clock Fact as `read_at` (conductor#542). While a write of the Card is newer than `read_at`, each Fact of
  # the Card is unknown to the Stops (conductor#600). It names each Fact by a field that no other Fact has: `label_ids`
  # and `ci_commit`.
  defp read_at(cards, %{card: card, label_ids: _ids}, now), do: put_in(cards[card].read_at, now)

  defp read_at(cards, %{card: card, ci_commit: _commit}, now),
    do: put_in(cards[card].read_at, now)

  # The first `Column` Fact of the Card since the start ends the Card's unknown state (conductor#649): the entry keeps
  # the time of the last Clock Fact as `known_at`. A wait of the Card starts no earlier than it, as no Sensor read the
  # whole Card before. It names the Fact by its field `column`, which no other Fact has.
  defp read_at(cards, %{card: card, column: _column}, now),
    do: update_in(cards[card].known_at, &(&1 || now))

  defp read_at(cards, _fact, _now), do: cards

  # Gives the Engineers their turns (StateKeeper.EngineerQueue, through CardMarks) with what the newest Engineers Fact
  # saw, `seen`, and publishes the Events.
  defp turns(state, seen) do
    {events, turns} =
      CardMarks.turns(state.cards, state.build_order, seen, state.turns, state.stops.now)

    publish_all(events)
    %{state | turns: turns}
  end

  # The Card of each running Engineer of the newest Engineers Fact that the StateKeeper does not hold (conductor#541). A
  # session of no Card (nil) has none.
  defp unheld_engineers(%{cards: cards, stops: %{engineers: engineers}}),
    do:
      for(
        %{card: card} <- engineers,
        is_binary(card),
        not read?(cards[card]),
        uniq: true,
        do: card
      )

  # The Card of each open Stop that the StateKeeper does not hold and that no running Engineer names (conductor#542):
  # its Stop stays open until the Board Sensor reads the Card. A failed read of the table names none, and the next
  # pass reads it again.
  defp unheld_stops(%{cards: cards} = state) do
    engineers = unheld_engineers(state)

    for {:ok, open} <- [StopRecorder.open()],
        {card, _stop} <- open,
        not read?(cards[card]),
        card not in engineers,
        do: card
  end

  # True when the Board Sensor read the Card since the start: its Facts hold a column (`Conductor.Core.Work.over/2`,
  # conductor#649). A Card that only the GitHost Sensor read so far is not read: the Board Sensor reads it still.
  defp read?(%{facts: %{column: _column}}), do: true
  defp read?(_entry), do: false

  # The time of the last Clock Fact in Unix seconds, or nil before the first.
  defp clock(%{now: nil}), do: nil
  defp clock(stops), do: StopRecorder.now(stops)

  # Publishes each Event of `events` on the EventBus, in order.
  defp publish_all(events) do
    for event <- events, do: EventBus.publish(event)
    :ok
  end

  # Publishes the Events of `card` when its Facts and walk go from those of `entry` to `facts` and `walk`.
  defp publish(card, entry, facts, walk) do
    events =
      Events.of_update(card, entry.facts, facts, entry.walk, walk) ++
        Events.of_ending(card, {entry.facts, entry.walk}, {facts, walk}, entry.engineer? == true)

    publish_all(events)
    events
  end

  # Publishes the Event of the Checks that the walk of `card` ran on its pull request, when they changed (conductor#54).
  defp publish_checks(card, entry, facts, results) do
    events = Events.of_checks(card, {entry.facts, entry.results}, {facts, results})
    publish_all(events)
    events
  end

  # Marks the Engineer of each Card from the Engineers Fact (StateKeeper.CardMarks), with the Commands in flight
  # (conductor#538), and publishes the Events of the marks.
  defp mark_engineers(cards, fact) do
    {cards, events} = CardMarks.mark_engineers(cards, fact, CardMarks.acting())
    publish_all(events)
    cards
  end

  # Each grant for a Card in Done ends with it. At the step into Done, the Card's jobs that ran go (conductor#196).
  defp done(card, before) do
    :ok = Grants.end_card(card)
    if not done?(before), do: CardTable.delete_jobs(card)
    :ok
  end

  defp done?(walk), do: match?(%{stage: :done}, walk)
end
