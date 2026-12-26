defmodule Conductor.Inputs.API.Queries.Performance do
  @moduledoc """
  The Queries of how well Conductor and its code work. The Owner and the TechLead read them; an Engineer may not.

  - `refactor_list/1`: the TechLead's weekly refactor list (conductor#210; `Conductor.Core.RefactorList`): the week,
    and the code that the code review scored lowest in it, the lowest Score first, each with its Card, commit, round,
    reason and the files of its pull request. The TechLead proposes refactor Cards from it. Before the first weekly
    pass the week is nil and the list is empty.

  - `punch_list/1` (conductor#94): the Punch list of the Stops (`Conductor.Core.PunchList`): each Cause of a Stop once, with the total
    time of its Stops, its count of Stops and its 3 longest Cards, the most total time first. An open Stop counts to
    the time of the last Clock Fact. The TechLead names the hotspots to fix from it.
  - `measures/2` (conductor#94): the saved Performance measures of one day or one week (`Conductor.Core.Measures`), each
    with its value, its goal (Speed or Reliability) and its target. The period is a day of the Owner's time zone, such
    as `2026-12-06`, or an ISO week, such as `2026-W49`; with no period, the newest saved week. A measure with no data
    has the value `"not measured"`. The Measures Sensor and the StateKeeper compute every value; no Command writes one.
  - `refusals/2` (conductor#761): how often each rule of Conductor refused or warned a session in the last days: the hook,
    the rule, the Role and the count, the highest count first. The Owner decides from it which rules to keep. No line
    holds a command, a reply or a secret.
  - `today/1` (conductor#581, conductor#619): the nine measures of the last 24 hours by the hour, for the Progress
    page. The StateKeeper computes them at each read. It gives the window and each hour of it with its measures. A
    measure with no data has the value `:not_measured`.
  - `cards_per_day/1` (conductor#733): the Cards merged on each of the last 29 full days, the oldest first, for the
    Progress page. A day with no saved measures has nil. The page adds the count of today from `today/1`.
  - `capacity/1` (conductor#732): the six charts of the section Capacity of the Progress page, with the last 24 hours
    of the CI places, the CPU, the memory and the disk. The CapacityHours Sensor reads the store of the machine metrics at each
    call. A store that does not answer gives charts with no value, not an error.

  The StateKeeper reads the list, the Stops and the measures in its own process.
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Inputs.Sensors.CapacityHours
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The newest refactor list, when the Authorizer allows `scope` to read it; `{:error, reason}` when the StateKeeper
  cannot read it.
  """
  @spec refactor_list(Scope.t()) :: {:ok, map()} | {:error, term()}
  def refactor_list(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_refactor_list, :refactor_list),
         do: StateKeeper.refactor_list()
  end

  @doc """
  The time of the Punch list and its Causes, when the Authorizer allows `scope` to read it; `{:error, reason}` when the
  StateKeeper cannot read the Stops.
  """
  # Its own work budget (conductor#611): about 1.5 times the 2,966,833 reductions at master, with the data of 1,000
  # Card runs. The StateKeeper ranks every Stop that its table keeps.
  @doc work_budget: 4_500_000
  @spec punch_list(Scope.t()) :: {:ok, map()} | {:error, term()}
  def punch_list(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_punch_list, :punch_list),
         do: StateKeeper.punch_list()
  end

  @doc """
  The period and its measures, when the Authorizer allows `scope` to read them; `{:error, reason}` when the StateKeeper
  cannot read them. A period with no saved measures gives none.
  """
  @spec measures(Scope.t(), String.t() | nil) :: {:ok, map()} | {:error, term()}
  def measures(%Scope{} = scope, period) do
    with :ok <- Authorizer.authorize(scope, :read_measures, :measures),
         do: StateKeeper.measures(period)
  end

  @doc """
  The first and the last day, and the count of each rule that refused or warned a session on them, when the Authorizer
  allows `scope` to read them; `{:error, reason}` when the StateKeeper cannot read them. The last `days` days in UTC
  end with today. A rule that refused nothing has no line.
  """
  @spec refusals(Scope.t(), pos_integer()) :: {:ok, map()} | {:error, term()}
  def refusals(%Scope{} = scope, days) do
    with :ok <- Authorizer.authorize(scope, :read_refusals, :refusals),
         do: StateKeeper.refusals(days)
  end

  @doc """
  The nine measures of the last 24 hours by the hour (`StateKeeper.today/0`), when the Authorizer allows `scope` to read the measures;
  `{:error, reason}` when the StateKeeper cannot read them. Before the Measures Sensor read today, no hour.
  """
  @spec today(Scope.t()) :: {:ok, map()} | {:error, term()}
  def today(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_measures, :measures),
         do: StateKeeper.today()
  end

  @doc """
  The Cards merged on each of the last 29 full days (`StateKeeper.cards_per_day/0`), when the Authorizer allows `scope`
  to read the measures; `{:error, reason}` when the StateKeeper cannot read them. No day before the first Clock Fact.
  """
  @spec cards_per_day(Scope.t()) :: {:ok, [map()]} | {:error, term()}
  def cards_per_day(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_measures, :measures),
         do: StateKeeper.cards_per_day()
  end

  @doc """
  The hours and the charts of the section Capacity (`Conductor.Inputs.Sensors.CapacityHours.read/0`), when the
  Authorizer allows `scope` to read the measures; `{:error, reason}` when the StateKeeper cannot read them. Nil before
  the first Clock Fact.
  """
  # Its own work budget: about 1.5 times its 27,905 reductions, with 24 hours of samples of two machines
  # (conductor#732). Each sample goes into the average of its hour.
  @doc work_budget: 42_000
  @spec capacity(Scope.t()) :: {:ok, map() | nil} | {:error, term()}
  def capacity(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_measures, :measures),
         do: CapacityHours.read()
  end
end
