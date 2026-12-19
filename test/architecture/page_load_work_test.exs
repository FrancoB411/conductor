defmodule Conductor.Architecture.PageLoadWorkTest do
  @moduledoc """
  Keeps the rule "Each page shows its frame within 1 second and all its data within 2 seconds, with the data of 1,000
  Card runs" in CI (conductor#603; guides/architecture/ui-and-operations.md, section 2). It counts the work of each
  load, never its time: a time limit fails on a busy CI runner, not on slow code (harness#246). On the workstation, the
  warning line of `ConductorWeb.Progress.load/1` names each load over 2 seconds.

  The test fills the StateKeeper to the size of 1,000 Card runs (guides/architecture/capacity.md): 30,000 entries of
  the Action log and 10,000 ended Stops (`Conductor.Runtime.Storage.FullRuns`), 12 open and 30 shipped milestones
  (`Conductor.MilestoneWorld.full_size/1`), and 5 running Engineers. Then it opens each
  live route of Conductor's pages in the router, so a new page gets the check with no edit. The mount of each page
  reads no StateKeeper and draws no graph, and its background load reads each Query at most once with each Role's Scope.
  The Storybook routes show the parts, not a page of Conductor, so the test leaves them out.

  It follows the pattern of `Harness.Test.LoadWork` of dendral/harness: each named read, with its limit. Mimic counts
  them, in its global mode, as the page's process and the task of its load read: `expect/4` gives the read count of
  each Query of each page and calls the real Query, `stub/3` names the process of each StateKeeper call, and `reject/1`
  fails each graph drawing. A new page that reads a Query names its reads in `@reads`.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and Mimic's global mode
  # replaces each function for every process.
  use ExUnit.Case, async: false
  use Mimic

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.API.Queries
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.FullRuns
  alias ConductorWeb.LaneComponents

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  @running Enum.map(1..5, &"conductor##{60_300 + &1}")

  # The reads of the background load of each page: each Query with the count of its reads. The Progress page reads the
  # to-do list once with each Role's Scope: the Owner's and the TechLead's. A page with no entry reads no Query.
  @reads %{
    "/progress" => [
      {Queries.Lanes, :run, 1},
      {Queries.Roadmap, :graph, 1},
      {Queries.ToDo, :run, 2},
      {Queries.Performance, :today, 1}
    ],
    "/controls" => [{Queries.Controls, :run, 1}]
  }

  @queries [Queries.Controls, Queries.Lanes, Queries.Performance, Queries.Roadmap, Queries.ToDo]

  setup :set_mimic_global

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    MilestoneWorld.record(MilestoneWorld.full_size(@t0))
    for card <- @running, do: Fake.add_card(card)
    EngineerRuns.run(@running, @t0, &drag_into_build/1)
    FullRuns.insert(@t0)
    :ok
  end

  # The paths of the live routes of Conductor's pages, with no parameter: one test for each, so each starts with no
  # expectation of Mimic.
  @routes for(
            %{
              plug: Phoenix.LiveView.Plug,
              path: path,
              metadata: %{phoenix_live_view: {module, _, _, _}}
            } <-
              ConductorWeb.Router.__routes__(),
            module |> inspect() |> String.starts_with?("ConductorWeb."),
            not String.contains?(path, [":", "*"]),
            do: path
          )

  test "the router holds the live routes of the Progress and the Controls page" do
    assert "/progress" in @routes and "/controls" in @routes
  end

  for path <- @routes do
    @path path

    test "the mount of #{path} reads no StateKeeper and draws no graph, and its load reads each Query at most once" do
      test = self()
      note_state_keeper_calls(test)
      reject(&LaneComponents.graph_layouts/1)
      expect_reads(Map.get(@reads, @path, []), test)

      {:ok, view, _html} = live(build_conn(), @path)
      _html = loaded(view)
      verify!()

      mounts = [test, view.pid]
      calls = drain([])

      assert for({:state_keeper, pid, f} <- calls, pid in mounts, do: f) == [],
             "the mount of #{@path} read the StateKeeper; a mount may never do it"

      queries = for {:query, pid, read} <- calls, do: {pid in mounts, read}
      assert for({true, read} <- queries, do: read) == [], "the mount of #{@path} read a Query"

      for {read, count} <- Enum.frequencies(for {false, read} <- queries, do: read) do
        assert count == 1,
               "the load of #{@path} read #{inspect(read)} #{count} times; at most 1 time"
      end
    end
  end

  test "the Progress page shows every panel with the data of 1,000 Card runs, with no graph drawn" do
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)

    for row <- 1..12,
        do: assert(has_element?(view, "#milestone-#{row} [data-graph-pending]"))

    assert has_element?(view, "#shipped-30")
    for card <- @running, do: assert(has_element?(view, "#lanes-stack-" <> dom(card)))
  end

  # Each Query of the page reads `count` times, and calls the real Query; every other Query reads no time. Each read
  # tells the test its process and its Role.
  defp expect_reads(reads, test) do
    for query <- @queries, {function, 1} <- query.__info__(:functions) do
      count = Enum.find_value(reads, 0, fn {q, f, n} -> {q, f} == {query, function} && n end)
      expect_read(query, function, count, test)
    end
  end

  defp expect_read(query, function, 0, _test), do: reject(query, function, 1)

  defp expect_read(query, function, count, test) do
    expect(query, function, count, fn %Conductor.Scope{role: role} = scope ->
      send(test, {:query, self(), {query, function, role}})
      call_original(query, function, [scope])
    end)
  end

  # Each call of a function of the StateKeeper tells the test its process, and calls the real function.
  defp note_state_keeper_calls(test) do
    for {function, arity} <- StateKeeper.__info__(:functions), arity <= 3 do
      stub(StateKeeper, function, passing(function, arity, test))
    end
  end

  defp passing(f, 0, t), do: fn -> pass(t, f, []) end
  defp passing(f, 1, t), do: fn a -> pass(t, f, [a]) end
  defp passing(f, 2, t), do: fn a, b -> pass(t, f, [a, b]) end
  defp passing(f, 3, t), do: fn a, b, c -> pass(t, f, [a, b, c]) end

  defp pass(test, function, args) do
    send(test, {:state_keeper, self(), function})
    call_original(StateKeeper, function, args)
  end

  defp drain(calls) do
    receive do
      {kind, _pid, _read} = call when kind in [:state_keeper, :query] -> drain([call | calls])
    after
      0 -> Enum.reverse(calls)
    end
  end

  defp dom(card), do: String.replace(card, "#", "-")
end
