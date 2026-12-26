defmodule Conductor.Inputs.Sensors.CapacityHoursTest do
  @moduledoc """
  The CapacityHours Sensor (conductor#732), against the recorded real answers of the store, and against a store that does
  not answer.
  """

  # Not async: the StateKeeper is a named process, and the test changes the store in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.MetricsStore
  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.CiJobs
  alias Conductor.Inputs.Sensors.Capacity.Queries
  alias Conductor.Inputs.Sensors.CapacityHours
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper

  # The time of the newest sample of the recording.
  @recorded 1_798_247_100

  @from_store ~w(cpu_busy memory_workstation memory_server disk_server)

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    :ok
  end

  defp read do
    assert {:ok, %{charts: charts}} = CapacityHours.read()
    Map.new(charts, &{&1.name, &1})
  end

  defp clock(at), do: :ok = StopsPass.run(DateTime.from_unix!(at))

  defp ci(runs) do
    _ = StateKeeper.update(%CiJobs{ci_runs: runs})
    _state = :sys.get_state(StateKeeper)
    :ok
  end

  test "Interfaces: the recorded answers fill the four charts of the machines" do
    clock(@recorded)

    # The queries one after the other first: a new recording loses an answer of queries that run at the same time.
    charts =
      Store.with_recording("metrics_store_charts", fn ->
        for {_kind, query} <- Queries.charts(),
            do: assert({:ok, _} = MetricsStore.last_day(query))

        read()
      end)

    for name <- @from_store do
      %{values: values} = charts[name]
      assert length(values) == 24
      assert Enum.all?(values, &(&1 > 0 and &1 < 100)), "#{name}: #{inspect(values)}"
    end
  end

  test "Zero: before the first Clock Fact there is no chart" do
    assert CapacityHours.read() == {:ok, nil}
  end

  test "Exceptions: a store that does not answer ends the read within the 2 seconds of the page" do
    clock(Store.now())
    Store.silent()
    {micros, charts} = :timer.tc(&read/0)
    assert micros < 2_000_000
    for name <- @from_store, do: assert(Enum.all?(charts[name].values, &is_nil/1))
  end

  test "Exceptions: a store that answers with an error gives no value" do
    clock(Store.now())
    Store.down()
    charts = read()
    for name <- @from_store, do: assert(Enum.all?(charts[name].values, &is_nil/1))
  end

  test "Boundaries: the hours of CI count until the newest read is an hour old" do
    now = Store.now()
    Store.answer([])

    clock(now)
    assert %{"ci_places" => %{loading?: true}} = read()

    job = %{
      name: "laws",
      needs: [],
      status: :running,
      conclusion: nil,
      started_at: now - 1800,
      ended_at: nil,
      again?: false
    }

    run = %{
      repo: "app",
      id: 1,
      workflow: "PR QA",
      created_at: now - 7200,
      over?: false,
      jobs: [job]
    }

    ci([run])
    assert %{"ci_places" => %{loading?: false, values: values}} = read()
    assert List.last(values) == 0.5

    clock(now + 3600)
    assert List.last(read()["ci_places"].values) == 0.5

    clock(now + 3601)
    assert %{"ci_places" => %{loading?: false, values: values}} = read()
    assert Enum.all?(values, &is_nil/1)
  end
end
