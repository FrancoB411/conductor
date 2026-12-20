defmodule Conductor.Features.Conductor611Test do
  # dendral/conductor#611: CI counts the work of each Query and each page load, with targets that it reads from the
  # code, and the Progress tray shows the p90 of today's page loads by the hour.
  #
  # The scenarios of the budget run the check of test/architecture/work_budget_test.exs (`ConductorWeb.WorkBudget`) on
  # the app and one more module. An Engineer's new module is a source file that the step compiles into a folder of the
  # code path, as `mix compile` does, so the module has its docs. The new live route recompiles the router from its
  # source with one more line, and each step gives the router back at its end.
  #
  # The scenarios of the tray end page loads at fixed times: they call the handler of the end of a page load
  # (`Conductor.Inputs.PageLoads.handle_event/4`) with a Clock that the step sets. Then the Measures Sensor reads them.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the store of page loads and the router are named, and one step recompiles the router.
  use Cabbage.Feature, async: false, file: "conductor-611.feature"

  require Conductor.FullSize

  import ConductorWeb.DisplayLoads, only: [loaded: 1, page_routes: 0]
  import Phoenix.ConnTest, only: [build_conn: 0, get: 2]
  import Phoenix.LiveViewTest

  alias Conductor.BoardActions
  alias Conductor.Inputs.API.Queries
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.PageLoads
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.ProgressMeasures
  alias ConductorWeb.WorkBudget

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST: the time of the full-size data.
  @t0 ~U[2026-12-07 15:00:00Z]

  # Mon 2026-12-07 in the Owner's time zone, America/New_York: today starts at midnight EST, 05:00 UTC.
  @midnight ~U[2026-12-07 05:00:00Z]

  @values %{"card" => "conductor#1", "period" => nil}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    # A new store of page loads, so no page load of another test counts.
    :ok = Supervisor.terminate_child(Conductor.Supervisor, PageLoads)
    {:ok, _pid} = Supervisor.restart_child(Conductor.Supervisor, PageLoads)
    %{conn: build_conn(), owner: Conductor.Scope.for_account("owner", :owner)}
  end

  # Scenario: A Query that does too much work fails CI

  defgiven ~r/^the stand-in StateKeeper holds the data of 1,000 Card runs\z/, _, _ do
    Conductor.FullSize.fill(@t0)
  end

  # The pull request copies the Punch list Query and its own budget, and reads the Punch list twice: every Stop twice.
  defgiven ~r/^a pull request makes one Query read every Stop twice\z/, _, _ do
    budget = WorkBudget.budget({Queries.Performance, :punch_list, 1}, 0)

    [query] =
      compile("twice", """
      defmodule Conductor.Inputs.API.Queries.Twice611 do
        @moduledoc "The Punch list, read twice."
        use Conductor.Query
        alias Conductor.Inputs.API.Queries.Performance

        @doc "The Punch list, read twice: every Stop twice."
        @doc work_budget: #{budget}
        def punch_list(scope) do
          _first = Performance.punch_list(scope)
          Performance.punch_list(scope)
        end
      end
      """)

    {:ok, %{query: query, own_budget: budget}}
  end

  defwhen ~r/^CI runs the work budget test\z/, _, context do
    works =
      case context do
        %{query: query, owner: owner} when is_atom(query) ->
          WorkBudget.query_works(
            Application.spec(:conductor, :modules) ++ [query],
            owner,
            @values,
            WorkBudget.default(:query)
          )

        %{path: _path} ->
          WorkBudget.page_works(page_routes(), WorkBudget.default(:page))
      end

    {:ok, %{works: works}}
  end

  defthen ~r/^the test fails and names the Query and its count of reductions\z/,
          _,
          %{works: works, own_budget: budget} do
    target = "Conductor.Inputs.API.Queries.Twice611.punch_list/1"
    %{count: count} = Enum.find(works, &(&1.target == target))

    assert WorkBudget.over(works) == [
             "#{target} did #{count} reductions, over its budget of #{budget}"
           ]

    :ok
  end

  # Scenario: A new Query falls under the budget with no edit

  defgiven ~r/^an Engineer adds a Query module under the Queries folder\z/, _, _ do
    [query] =
      compile("new_query", """
      defmodule Conductor.Inputs.API.Queries.New611 do
        @moduledoc "A new Query of an Engineer: the Action log of one Card."
        use Conductor.Query
        alias Conductor.Inputs.API.Queries.ActionLog

        @doc "The Action log of `card`."
        def run(scope, card), do: ActionLog.run(scope, card)
      end
      """)

    {:ok, %{query: query}}
  end

  defthen ~r/^the test measures the new Query with the default budget\z/, _, %{works: works} do
    assert %{count: count, budget: budget} =
             Enum.find(works, &(&1.target == "Conductor.Inputs.API.Queries.New611.run/2"))

    assert budget == WorkBudget.default(:query)
    assert count > 0
    assert WorkBudget.over(works) == []
    :ok
  end

  # Scenario: A new page falls under the budget with no edit

  defgiven ~r/^an Engineer adds a live route to the router\z/, _, _ do
    compile("new_page", """
    defmodule ConductorWeb.New611Live do
      @moduledoc "A new page of an Engineer: the Controls, loaded in the background."
      use ConductorWeb, :live_view

      import ConductorWeb.LoadInBackground

      alias Conductor.Inputs.API.Authenticator
      alias Conductor.Inputs.API.Queries.Controls

      @impl true
      def mount(_params, _session, socket) do
        socket = assign(socket, controls: nil)
        if connected?(socket), do: {:ok, load(socket)}, else: {:ok, socket}
      end

      @impl true
      def handle_async(:load, {:ok, controls}, socket),
        do: {:noreply, socket |> assign(controls: controls) |> load_ended(&load/1)}

      defp load(socket), do: load_in_background(socket, fn -> Controls.run(Authenticator.page_scope()) end)

      @impl true
      def render(assigns), do: ~H|<div id="new-611">{inspect(@controls)}</div>|
    end
    """)

    add_route(~s|live "/new-611", New611Live|)
    {:ok, %{path: "/new-611"}}
  end

  defthen ~r/^the test measures the background load of the new page\z/, _, %{
    works: works,
    path: path
  } do
    assert %{count: count, budget: budget, loads: 1} = Enum.find(works, &(&1.target == path))
    assert budget == WorkBudget.default(:page)
    assert count > 0
    assert WorkBudget.over(works) == []
    :ok
  end

  # Scenario: The Owner reads the page load time in the tray

  defgiven ~r/^Conductor loaded the Progress page 40 times between 9:00 and 10:00 today\z/,
           _,
           _ do
    {:ok, %{loads: for(k <- 0..39, do: DateTime.add(at(9, 0), k * 90))}}
  end

  # 36 loads take 1.48 s, and 4 take 3.2 s: the 90th percentile of 40 loads is the 36th, 1.48 s.
  defgiven ~r/^36 of those loads took less than 1.5 seconds\z/, _, %{loads: loads} do
    for {load, k} <- Enum.with_index(loads),
        do: record(load, if(k < 36, do: 1.48, else: 3.2))

    :ok
  end

  defwhen ~r/^the Owner opens the Progress page at 10:05\z/, _, context do
    {:ok, open(context, at(10, 5))}
  end

  defthen ~r/^"Page load \(p90\)" shows 1.5 s at 9 AM, on its goal of under 2 s\z/,
          _,
          %{view: view, measure: measure} do
    assert has_element?(view, "#performance-speed #measure-page_load", "Page load (p90)")
    assert at_hour(measure, :values, 9) == 1.48
    assert at_hour(measure, :states, 9) == :success
    # 10 AM holds no load yet: the Owner's own load ends after the Measures Sensor read.
    assert at_hour(measure, :values, 10) == nil
    :ok
  end

  # Scenario: An hour with no page load is not measured

  defgiven ~r/^Conductor loaded no page between 2:00 and 3:00 today\z/, _, _ do
    record(at(1, 30), 0.8)
    record(at(3, 30), 0.9)
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, context do
    {:ok, open(context, at(4, 0))}
  end

  defthen ~r/^"Page load \(p90\)" shows no point at 2 AM, not 0\z/,
          _,
          %{measure: measure, hours: hours} do
    assert Enum.map(1..3, &at_hour(measure, :values, &1)) == [0.8, nil, 0.9]
    assert at_hour(measure, :states, 2) == :idle

    page_load = Enum.find(Enum.find(hours, &(&1.hour == 2)).measures, &(&1.name == "page_load"))
    assert page_load.value == :not_measured
    :ok
  end

  # The Measures Sensor reads at `now`, then the Owner opens the Progress page. The page draws the hours of the one
  # Query of today; the measure is what the tray draws of them.
  defp open(%{conn: conn, owner: owner}, now) do
    MeasuresPass.run(now)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, today} = Queries.Performance.today(owner)
    measure = Enum.find(ProgressMeasures.of(today), &(&1.id == "measure-page_load"))
    %{view: view, measure: measure, hours: today.hours}
  end

  # The item of `key`, the values or the states of the chart, at the hour `hour` of the Owner's clock. The tray charts
  # the last 24 hours (conductor#619), so each clock hour shows once. The test finds the hour by its clock, not by its
  # place.
  defp at_hour(measure, key, hour) do
    index = Enum.find_index(measure.clock, &(&1 == hour))
    Enum.at(Map.fetch!(measure, key), index)
  end

  # The end of a page load that took `seconds`, at `at`.
  defp record(at, seconds) do
    duration = System.convert_time_unit(round(seconds * 1_000_000), :microsecond, :native)
    event = [:conductor, :page, :load, :stop]

    PageLoads.handle_event(event, %{duration: duration}, %{page: "progress"}, fn ->
      DateTime.to_unix(at)
    end)
  end

  defp at(hour, minute), do: DateTime.add(@midnight, hour * 3600 + minute * 60)

  # Compiles `source` as the file `name`.ex into a new folder of the code path, as `mix compile` does, so each module
  # has its docs, as in the build of the app. The test removes the modules and the folder at its end.
  defp compile(name, source) do
    dir = Path.join(System.tmp_dir!(), "conductor-611-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    file = Path.join(dir, name <> ".ex")
    File.write!(file, source)
    docs = Code.get_compiler_option(:docs)
    Code.put_compiler_option(:docs, true)

    {:ok, modules, _diagnostics} =
      try do
        Kernel.ParallelCompiler.compile_to_path([file], dir, return_diagnostics: true)
      after
        Code.put_compiler_option(:docs, docs)
      end

    true = Code.prepend_path(dir)

    on_exit(fn ->
      for module <- modules, do: {:code.purge(module), :code.delete(module), :code.purge(module)}
      Code.delete_path(dir)
      File.rm_rf!(dir)
    end)

    modules
  end

  # Recompiles the router from its source with `line` after the route of the Controls page. The test loads the router
  # of the build again at its end.
  defp add_route(line) do
    path = "lib/conductor_web/router.ex"
    source = File.read!(path)
    anchor = ~s|    live "/controls", ControlsLive\n|
    true = String.contains?(source, anchor)
    ignore = Code.get_compiler_option(:ignore_module_conflict)
    Code.put_compiler_option(:ignore_module_conflict, true)

    try do
      Code.compile_string(String.replace(source, anchor, anchor <> "    " <> line <> "\n"), path)
    after
      Code.put_compiler_option(:ignore_module_conflict, ignore)
    end

    on_exit(fn ->
      :code.purge(ConductorWeb.Router)
      {:module, _router} = :code.load_file(ConductorWeb.Router)
      :code.purge(ConductorWeb.Router)
    end)
  end
end
