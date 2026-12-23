defmodule Conductor.Features.Conductor730Test do
  # dendral/conductor#730: the count of a page load holds the work of one load, however long its background work takes.
  #
  # The old count depended on the speed of the machine: the wait for the page rendered the whole page again each time it
  # found a graph drawing that still ran. So each count here runs with slower drawings than the one before it, as on a
  # busy runner. The drawings only sleep longer, so the page does the same work.
  #
  # CI counts 3 loads, because 50 take over the 5 seconds that the Card gives this test. The 50 loads run by hand:
  # `WORK_BUDGET_LOADS=50 mix test test/features/conductor_730_test.exs`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the router are named, and Mimic's global mode replaces a function for every process.
  use Cabbage.Feature, async: false, file: "conductor-730.feature"
  use Mimic

  import ConductorWeb.NewCode, only: [add_route: 1, compile: 2]

  alias Conductor.FullSize
  alias Conductor.Inputs.API.Queries.Performance
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.WorkBudget

  require Conductor.FullSize

  @moduletag {:timeout, :timer.minutes(5)}

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  # How long each graph drawing of a load sleeps, in ms. The counts take these in turn.
  @sleeps [0, 5, 10]

  setup :set_mimic_global

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    FullSize.start(@t0)
  end

  # Scenario: The same page gives the same count

  defgiven ~r/^the data of 1,000 Card runs\z/, _, _ do
    # The setup filled the StateKeeper.
    assert length(FullSize.running()) == 5
    :ok
  end

  defwhen ~r/^the test counts the load of the Progress page 50 times\z/, _, _ do
    loads = String.to_integer(System.get_env("WORK_BUDGET_LOADS", "3"))

    counts =
      for sleep <- @sleeps |> Stream.cycle() |> Enum.take(loads) do
        stub(LaneComponents, :graph_layouts, fn graph ->
          Process.sleep(sleep)
          call_original(LaneComponents, :graph_layouts, [graph])
        end)

        [%{count: count}] =
          WorkBudget.page_works(["/progress"], WorkBudget.default(:page))

        count
      end

    {:ok, %{counts: counts}}
  end

  defthen ~r/^the highest count is at most 10% over the lowest\z/, _, %{counts: counts} do
    {lowest, highest} = Enum.min_max(counts)
    assert highest <= lowest * 1.1, "the counts go from #{lowest} to #{highest}"
    :ok
  end

  # Scenario: A page that does twice the work still fails

  # Two new pages with one budget, that of the Query they read: one reads it once, and the other reads it twice.
  defgiven ~r/^a page that reads its data twice\z/, _, _ do
    budget = WorkBudget.budget({Performance, :punch_list, 1}, 0)
    for {name, reads} <- [{"Once730Live", 1}, {"Twice730Live", 2}], do: page(name, reads, budget)

    add_route(~s|live "/once-730", Once730Live\n    live "/twice-730", Twice730Live|)
    {:ok, %{budget: budget}}
  end

  defwhen ~r/^the work budget test runs\z/, _, _ do
    works = WorkBudget.page_works(["/once-730", "/twice-730"], WorkBudget.default(:page))
    {:ok, %{works: works}}
  end

  defthen ~r/^the test fails and names the page and its count\z/,
          _,
          %{works: [_once, %{count: count}] = works, budget: budget} do
    assert WorkBudget.over(works) == [
             "/twice-730 did #{count} reductions, over its budget of #{budget}"
           ]

    :ok
  end

  # The new page `name`, which reads the Punch list `reads` times in its background load.
  defp page(name, reads, budget) do
    compile(Macro.underscore(name), """
    defmodule ConductorWeb.#{name} do
      @moduledoc "A new page of an Engineer: the Punch list."
      @moduledoc work_budget: #{budget}
      use ConductorWeb, :live_view

      import ConductorWeb.LoadInBackground

      alias Conductor.Inputs.API.Authenticator
      alias Conductor.Inputs.API.Queries.Performance

      @impl true
      def mount(_params, _session, socket) do
        if connected?(socket), do: {:ok, load(socket)}, else: {:ok, socket}
      end

      @impl true
      def handle_async(:load, {:ok, _reads}, socket), do: {:noreply, load_ended(socket, &load/1)}

      defp load(socket) do
        load_in_background(socket, fn ->
          for _read <- 1..#{reads}, do: Performance.punch_list(Authenticator.page_scope())
        end)
      end

      @impl true
      def render(assigns), do: ~H|<div id="new-730"></div>|
    end
    """)
  end
end
