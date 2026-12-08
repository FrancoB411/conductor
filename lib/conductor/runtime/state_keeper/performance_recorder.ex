defmodule Conductor.Runtime.StateKeeper.PerformanceRecorder do
  @moduledoc """
  The helper of the StateKeeper that records and reads how well Conductor works (conductor#94): the merge history of
  the Cards (`StateKeeper.MergeTable`), from which the merge budget comes (`Conductor.Core.Stops.merge_budget/1`), the
  Punch list of the Stops (`Conductor.Core.PunchList`), and the Performance measures of each day and week
  (`Conductor.Core.Measures`, saved by `StateKeeper.MeasureTable`). Only the StateKeeper's helpers call it, so the
  StateKeeper stays the one owner of the tables (guides/architecture/boundary.md, rule 11). Each function takes the
  time of the last Clock Fact from its caller. A failed read or write gives `:error`; its table logs it.
  """

  alias Conductor.Core.Measures
  alias Conductor.Core.PunchList
  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.MergeTable
  alias Conductor.Runtime.StateKeeper.ProgressView
  alias Conductor.Runtime.StateKeeper.StopTable

  @doc """
  At a Clock Fact at `now`, writes the merge history of `cards`, the StateKeeper's Cards (`StateKeeper.MergeTable`), and
  gives the green time of each Card in Review with green CI, and the merge budget. It reads the merge times only while
  a Card is green.
  """
  @spec merge_times(map(), DateTime.t()) ::
          {:ok, %{green: %{binary() => DateTime.t()}, merge_budget: pos_integer()}} | :error
  def merge_times(cards, now) do
    with {:ok, green} <- MergeTable.update(cards, now),
         {:ok, waits} <- if(green == %{}, do: {:ok, []}, else: MergeTable.waits()),
         do: {:ok, %{green: green, merge_budget: Stops.merge_budget(waits)}}
  end

  @doc """
  Marks the newest merge when `fact`, a `DeployFailed` Fact, names a failed commit other than the one of `kept`, the
  Fact kept before (conductor#213): a failed Deploy follows the newest merge, for the change failure rate.
  """
  @spec deploy_failed(map() | nil, map()) :: :ok | :error
  def deploy_failed(kept, fact) do
    commit = Map.get(fact, :commit)

    if commit != nil and commit != Map.get(kept || %{}, :commit),
      do: MergeTable.mark_deploy_failed(),
      else: :ok
  end

  @doc """
  The Punch list of every Stop that the table keeps at `now`: the time, and each Cause once, the most total time first.
  No Cause before the first Clock Fact (`now` nil).
  """
  @spec punch_list(DateTime.t() | nil) ::
          {:ok, %{at: DateTime.t() | nil, causes: [PunchList.entry()]}} | :error
  def punch_list(nil), do: {:ok, %{at: nil, causes: []}}

  def punch_list(now) do
    with {:ok, stops} <- StopTable.all(),
         do: {:ok, %{at: now, causes: PunchList.rank(stops, now)}}
  end

  @doc """
  The periods whose measures are due at `now` (`Conductor.Core.Measures.due/1`) and not saved yet, each with the Cards
  merged in it. None before the first Clock Fact (`now` nil).
  """
  @spec measures_due(DateTime.t() | nil) :: {:ok, [map()]} | :error
  def measures_due(nil), do: {:ok, []}

  def measures_due(now) do
    Enum.reduce_while(Measures.due(now), {:ok, []}, fn period, {:ok, due} ->
      case due(period) do
        {:ok, nil} -> {:cont, {:ok, due}}
        {:ok, period} -> {:cont, {:ok, due ++ [period]}}
        :error -> {:halt, :error}
      end
    end)
  end

  defp due(%{period: period, from: from, to: to} = due) do
    with {:ok, false} <- MeasureTable.saved?(period),
         {:ok, merges} <- MergeTable.merged_between(from, to) do
      {:ok, Map.put(due, :cards, Enum.uniq(for merge <- merges, do: merge.card))}
    else
      {:ok, true} -> {:ok, nil}
      :error -> :error
    end
  end

  @doc """
  Computes the measures of the period of `fact`, a `MeasureInputs` Fact, from `fact` and the StateKeeper's tables, and
  saves them at `now`; `:error` before the first Clock Fact (`now` nil).
  """
  @spec save_measures(DateTime.t() | nil, struct()) :: :ok | :error
  def save_measures(nil, _fact), do: :error

  def save_measures(now, fact) do
    with {:ok, inputs} <- inputs(fact),
         do: MeasureTable.save(fact.period, fact.from, Measures.compute(inputs), now)
  end

  # The inputs of `Conductor.Core.Measures.compute/1`: the Fact, and what the StateKeeper's tables hold of its period.
  defp inputs(%{from: from, to: to} = fact) do
    with {:ok, merges} <- MergeTable.merged_between(from, to),
         {:ok, recorded} <- recorded(from, to, merges),
         do: {:ok, fact |> Map.from_struct() |> Map.merge(recorded)}
  end

  defp recorded(from, to, merges) do
    with {:ok, later} <- MergeTable.merges(),
         {:ok, stops} <- StopTable.ended_between(from, to),
         {:ok, tokens} <- MeasureTable.tokens(Enum.map(merges, & &1.card)),
         do:
           {:ok,
            %{
              merges: Enum.map(merges, &Map.from_struct/1),
              later: later,
              stops: stops,
              tokens: tokens
            }}
  end

  @doc "The saved measures of `period`, or of the newest week for nil (`StateKeeper.MeasureTable.of/1`)."
  defdelegate measures(period), to: MeasureTable, as: :of

  @typedoc "One lane of the Progress page (conductor#182)."
  @type lane :: ProgressView.lane()

  @doc "The lanes of the Progress page (`StateKeeper.ProgressView.lanes/4`)."
  defdelegate lanes(cards, engineers, dependencies, now), to: ProgressView

  @doc "The roadmap graph of the newest `Dependencies` Fact (`StateKeeper.ProgressView.roadmap/1`)."
  defdelegate roadmap(dependencies), to: ProgressView

  @doc "The ISO week `week` and the `count - 1` weeks before it, for the trend of the measures (conductor#182)."
  defdelegate weeks(week, count), to: Measures

  @doc "Saves the row of the burn-down of the day of `now` when it is due (`StateKeeper.ProgressView.count/3`)."
  defdelegate count_burn_down(counted_on, now, dependencies), to: ProgressView, as: :count

  @doc "Each saved day of the burn-down, the oldest first (`StateKeeper.ProgressView.burn_down/0`)."
  defdelegate burn_down(), to: ProgressView
end
