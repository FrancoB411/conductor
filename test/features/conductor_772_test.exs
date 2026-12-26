defmodule Conductor.Features.Conductor772Test do
  # conductor#772: Conductor judges a container by the memory that the kernel cannot free, so file cache does not warn.
  # The Capacity Sensor reads through the real Adapter. A plug stands in for the store: it holds both metrics of the
  # container, and answers with the one that the query names.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and the test changes the store in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-772.feature"

  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.Capacity
  alias Conductor.StateKeeperReads

  @container %{"host" => "dendral-server", "name" => "metrics-cadvisor"}
  @signal "dendral-server container metrics-cadvisor memory"

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, so no signal of another test is left.
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    :ok
  end

  # Scenario: A container holds much file cache

  defgiven ~r/^a container with 97% of its limit as working set and 41% as RSS\z/, _, _context do
    answer(container_working_set: 97, container: 41)
  end

  defthen ~r/^no warning names the container\z/, _, _context do
    # The Sensor read the container, and no list holds it.
    assert %{state: :ok} = StateKeeperReads.capacity()[@signal]
    for actor <- [:tech_lead, :owner], do: assert(items(actor) == [])
    :ok
  end

  # Scenario: A container runs out of memory

  defgiven ~r/^a container with 80% of its limit as RSS\z/, _, _context do
    answer(container_working_set: 80, container: 80)
  end

  defthen ~r/^the TechLead's to-do list holds one item for the container\z/, _, _context do
    assert [%{waits_on: @signal <> " at 80% of 90% (89% of budget)"}] = items(:tech_lead)
    assert items(:owner) == []
    :ok
  end

  # Both scenarios

  defwhen ~r/^the Capacity Sensor reads\z/, _, _context do
    assert Capacity.read() == :ok
    :ok
  end

  # The store holds each metric of the container at one value for 24 hours, in percent of the container's limit.
  defp answer(shares),
    do:
      Store.answer(for {kind, share} <- shares, do: {kind, @container, Store.line(share, share)})

  defp items(actor),
    do: for(%{signal: @signal} = item <- StateKeeperReads.capacity_items(actor), do: item)
end
