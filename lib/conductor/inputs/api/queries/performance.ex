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
  - `measures/2` (conductor#94): the Performance measures of one day or one week (`Conductor.Core.Measures`), each with its value,
    its goal (Speed or Reliability) and its target. The period is a UTC day, such as `2026-12-06`, or an ISO week, such
    as `2026-W49`; with no period, the newest saved week. A measure with no data has the value `"not measured"`. The
    Measures Sensor and the StateKeeper compute every value; no Command writes one.
  - `weeks/2` (conductor#182): the measures of the newest saved week and of the weeks before it, the oldest first, for
    the trend of each measure on the Progress page. It reads each week with `measures/2`, so it computes no measure.

  The StateKeeper reads the list, the Stops and the measures in its own process.
  """

  use Conductor.Query

  alias Conductor.Authorizer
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
  The measures of the newest saved week and of the `count - 1` weeks before it, the oldest first, each as `measures/2`
  gives it: a week with no saved measures gives none. Before the first saved week, no week. `{:error, reason}` when
  the Authorizer refuses `scope` or the StateKeeper cannot read the measures.
  """
  @spec weeks(Scope.t(), pos_integer()) :: {:ok, [map()]} | {:error, term()}
  def weeks(%Scope{} = scope, count) do
    case measures(scope, nil) do
      {:ok, %{period: nil}} ->
        {:ok, []}

      {:ok, %{period: newest}} ->
        with {:ok, weeks} <- StateKeeper.weeks(newest, count), do: each_week(scope, weeks)

      error ->
        error
    end
  end

  defp each_week(scope, weeks) do
    Enum.reduce_while(Enum.reverse(weeks), {:ok, []}, fn week, {:ok, read} ->
      case measures(scope, week) do
        {:ok, measures} -> {:cont, {:ok, [measures | read]}}
        error -> {:halt, error}
      end
    end)
  end
end
