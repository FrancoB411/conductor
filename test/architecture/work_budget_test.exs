defmodule Conductor.Architecture.WorkBudgetTest do
  @moduledoc """
  Keeps the rule "Each Query and each page load stays under its work budget, with the data of 1,000 Card runs" in CI
  (conductor#611; dendral/guides testing.md, "Speed Has a Budget at Three Layers"). It counts reductions, never time:
  a time limit fails on a busy CI runner, not on slow code.

  The test fills the StateKeeper to the size of 1,000 Card runs, as `Conductor.Architecture.PageLoadWorkTest` does.
  Then it reads its targets from the code (`ConductorWeb.WorkBudget`): each function of each Query module of the app,
  and each live route of Conductor's pages. So a new Query or a new page falls under the budget with no edit here.
  It calls each Query with the Owner's Scope, and loads each page, once to warm up and once to count.

  A target fails over its budget, and the test names the target and its count. The default budgets and their counts at
  master live in `ConductorWeb.WorkBudget.default/1`. A big target declares its own budget in the metadata of its
  docs, with its reason in a comment.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  require Conductor.FullSize

  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.Core.Facts.CiJobs
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.DisplayLoads
  alias ConductorWeb.WorkBudget

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  # The value of each argument of a Query after the Scope, by its name in the Query's docs: a Card of the full-size
  # data, no period, which reads the newest saved week, and each day of the refusals that the table keeps.
  @values %{"card" => "conductor#1", "period" => nil, "days" => 56}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Conductor.FullSize.start(@t0)
    fill_capacity(DateTime.to_unix(@t0))
  end

  # The section Capacity at full size (conductor#732): the 5,000 CI jobs that the StateKeeper keeps, all in the last 24
  # hours, and a store with 24 hours of the CPU, the memory and six disks of two machines.
  defp fill_capacity(now) do
    runs = for n <- 1..1_000, do: ci_run(n, now - n * 86)
    :ok = StateKeeper.update(%CiJobs{ci_runs: runs})

    Store.answer(
      for host <- ["Workstation-1", "server"],
          {kind, disks} <- [cpu: 1, memory: 1, disk: 3],
          disk <- 1..disks do
        labels = %{"host" => host, "device" => "disk-#{disk}", "mountpoint" => "/#{disk}"}
        {kind, labels, Store.line(20, 70, now)}
      end
    )
  end

  defp ci_run(id, at) do
    jobs =
      for n <- 1..5,
          do: %{
            name: "job-#{n}",
            needs: [],
            status: :done,
            conclusion: "success",
            started_at: at + 60,
            ended_at: at + 360,
            again?: false
          }

    %{repo: "app", id: id, workflow: "PR QA", created_at: at, over?: true, jobs: jobs}
  end

  test "the test finds each Query module of the app and each page of the router" do
    modules =
      Application.spec(:conductor, :modules)
      |> WorkBudget.queries()
      |> Enum.map(&elem(&1, 0))
      |> Enum.uniq()

    assert length(modules) >= 9
    assert length(DisplayLoads.page_routes()) >= 3
  end

  test "each Query stays under its work budget with the data of 1,000 Card runs" do
    scope = Conductor.Scope.for_account("owner", :owner)

    works =
      WorkBudget.query_works(
        Application.spec(:conductor, :modules),
        scope,
        @values,
        WorkBudget.default(:query)
      )

    assert WorkBudget.over(works) == []
  end

  test "each page load stays under its work budget with the data of 1,000 Card runs" do
    works = WorkBudget.page_works(DisplayLoads.page_routes(), WorkBudget.default(:page))
    assert WorkBudget.over(works) == []
  end
end
