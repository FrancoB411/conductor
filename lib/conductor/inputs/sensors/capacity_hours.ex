defmodule Conductor.Inputs.Sensors.CapacityHours do
  @moduledoc """
  Reads the last 24 hours of the machines from the store of the machine metrics, through the MetricsStore Adapter, when
  the Owner opens the Progress page (conductor#732). It gives the six charts of the section Capacity
  (`Conductor.Core.CapacityCharts`), with the hours of CI that the StateKeeper keeps.

  It sends no Fact, and changes nothing. The reads of the Capacity Sensor alone say whether Conductor reaches the store.

  The three queries run at the same time, and each one stops after half a second. So a store that does not answer never
  holds up the page. A query that failed gives no value, and the other charts show theirs.

  **Bound:** each chart holds 24 values, in memory only, while the page shows them.
  """

  alias Conductor.Adapters.MetricsStore
  alias Conductor.Core.CapacityCharts
  alias Conductor.Inputs.Sensors.Capacity.Queries
  alias Conductor.Runtime.StateKeeper

  # The three queries together take about 20 ms, and the page has 2 seconds for its whole load.
  @timeout 500

  @doc """
  The hours and the charts (`Conductor.Core.CapacityCharts.of/2`), nil before the first Clock Fact; `{:error, reason}`
  when the StateKeeper does not answer.
  """
  @spec read() :: {:ok, map() | nil} | {:error, term()}
  def read do
    with {:ok, %{now: now} = kept} <- StateKeeper.ci_hours(),
         do: {:ok, now && CapacityCharts.of(Map.put(kept, :series, series()), workstation())}
  end

  defp series do
    queries = Queries.charts()

    answers =
      Task.async_stream(queries, fn {kind, query} -> {kind, MetricsStore.last_day(query)} end,
        max_concurrency: length(queries),
        timeout: @timeout,
        on_timeout: :kill_task
      )

    for {:ok, {kind, {:ok, series}}} <- answers, into: %{}, do: {kind, series}
  end

  defp workstation, do: Application.fetch_env!(:conductor, __MODULE__)[:workstation]
end
