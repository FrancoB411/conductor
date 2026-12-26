defmodule Conductor.Features.Conductor670Test do
  # conductor#670: Conductor catalogs each CI job with its run time and its queue wait, and warns the TechLead when a
  # job or the queue nears its budget. The app's loop of the CI Sensor ticks in manual mode, and reads the runs of the
  # Gitea twin through the real Gitea Adapter. The Owner and the TechLead read their lists from the StateKeeper.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and the test changes the Git host in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-670.feature"

  # A read past its time limit logs its end.
  @moduletag :capture_log

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Capacity
  alias Conductor.Core.CiCatalog
  alias Conductor.Inputs.SensorLoops
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads

  @now 1_798_227_000

  @workflow """
  name: PR QA
  on: pull_request
  jobs:
    image:
      runs-on: ubuntu-latest
    lint:
      runs-on: ubuntu-latest
    laws:
      needs: image
      runs-on: ubuntu-latest
  """

  # The Poller of the CI Sensor stops a read after this long, in milliseconds. The slow test has a shorter limit.
  @limit 5_000

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, so no run of another test is left.
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)

    _org = Twin.new_org()
    :ok = Twin.commit_file("conductor", ".gitea/workflows/pr-qa.yml", @workflow)
    clock(@now)
    {:ok, %{loop: SensorLoops.start(:ci, tags[:limit] || @limit)}}
  end

  # Scenario: A new job name appears

  defgiven ~r/^no budget names the job "PR QA \/ lint"\z/, _, _context do
    refute Map.has_key?(Application.fetch_env!(:conductor, CiCatalog)[:jobs], "PR QA / lint")
    :ok
  end

  defwhen ~r/^the CI Sensor reads its first 20 runs\z/, _, %{loop: loop} do
    # 18 runs of 2 minutes and 2 of 4 minutes: the 90th percentile is 2 minutes.
    for n <- 1..20, do: run(n, @now - n * 600, [job("lint", 5, if(n > 18, do: 240, else: 120))])
    read(loop)
  end

  defthen ~r/^the catalog holds the job with a budget of 1.25 times the 90th percentile of its run time\z/,
          _,
          _context do
    assert %{"conductor PR QA / lint" => %{budget: 2.5, run_time: 2.0, runs: 20}} =
             StateKeeperReads.ci_catalog()

    assert StateKeeperReads.capacity_items(:tech_lead) == []
    :ok
  end

  # Scenario: The laws job grows

  defgiven ~r/^the budget of the job "PR QA \/ laws" is 5 minutes\z/, _, _context do
    assert Application.fetch_env!(:conductor, CiCatalog)[:jobs]["PR QA / laws"] == 5
    :ok
  end

  defwhen ~r/^its 90th percentile over the last 24 hours reaches 4 minutes 30 seconds\z/,
          _,
          %{loop: loop} do
    for n <- 1..10,
        do: run(n, @now - n * 3600, [job("image", 0, 10), job("laws", 15, 240 + 30 * div(n, 9))])

    read(loop)
  end

  defthen ~r/^the TechLead's to-do list holds one item for the job, at 90% of its budget\z/,
          _,
          _context do
    assert [%{waits_on: words}] = StateKeeperReads.capacity_items(:tech_lead)
    assert words == "CI job conductor PR QA / laws at 4 min 30 s of 5 min (90% of budget)"
    assert StateKeeperReads.capacity_items(:owner) == []
    :ok
  end

  # Scenario: The runner stops taking jobs

  defgiven ~r/^a job waits in the queue and no job runs\z/, _, %{loop: loop} do
    run(1, @now - 5, [job("image", 1, 4), %{name: "laws", status: "queued"}])
    read(loop)
    assert StateKeeperReads.capacity_items(:tech_lead) == []
    :ok
  end

  defwhen ~r/^the CI Sensor reads 10 minutes later\z/, _, %{loop: loop} do
    clock(@now + 600)
    read(loop)
  end

  defthen ~r/^the TechLead's list holds the item "(?<words>.+)"\z/, %{words: words}, _context do
    assert [%{waits_on: ^words}] = StateKeeperReads.capacity_items(:tech_lead)
    assert StateKeeperReads.capacity_items(:owner) == []
    :ok
  end

  defthen ~r/^past 30 minutes the item is past its budget, and the Owner gets no email\z/, _, %{
    loop: loop
  } do
    clock(@now + 1860)

    Flow.with_flow(fn ->
      read(loop)
      Oban.drain_queue(queue: :default)
    end)

    # conductor#782: only the TechLead ends it, so it stays on the TechLead's list.
    assert [%{waits_on: "a CI job waits 31 minutes and the runner runs nothing", state: :over}] =
             StateKeeperReads.capacity_items(:tech_lead)

    assert StateKeeperReads.capacity_items(:owner) == []
    refute_received {:alert_flow_got, _message}
    :ok
  end

  # Scenario: The queue grows

  defgiven ~r/^the budget of the 90th percentile of the queue wait is 5 minutes\z/, _, _context do
    assert Capacity.budget(:ci_queue) == 5
    :ok
  end

  defwhen ~r/^the queue wait of the last hour reaches 4 minutes at the 90th percentile\z/,
          _,
          %{loop: loop} do
    for n <- 1..10, do: run(n, @now - 600 - n * 60, [job("lint", 240, 20)])
    read(loop)
  end

  defthen ~r/^the TechLead's list holds one item for the queue\z/, _, _context do
    assert [%{waits_on: "CI queue wait at 4 min of 5 min (80% of budget)"}] =
             StateKeeperReads.capacity_items(:tech_lead)

    assert StateKeeperReads.capacity_items(:owner) == []
    :ok
  end

  @tag limit: 1_000
  test "a Gitea that answers slowly: the read stops at its time limit, and the next read tries again",
       %{loop: loop} do
    assert Application.fetch_env!(:conductor, Conductor.Runtime.Poller)[:ci_timeout] == @limit
    config = Application.fetch_env!(:conductor, Gitea)
    on_exit(fn -> Application.put_env(:conductor, Gitea, config) end)
    waits = fn _conn -> receive do: (:never -> :ok) end

    Application.put_env(
      :conductor,
      Gitea,
      Keyword.put(config, :req_options, plug: waits)
    )

    assert {:ok, :timeout} = tick(loop)
    assert %{failures: 1, result: :timeout} = StateKeeperReads.sensor_reads()[:ci]

    Application.put_env(:conductor, Gitea, config)
    run(1, @now - 600, [job("lint", 5, 60)])
    assert {:ok, :normal} = tick(loop)
    assert %{failures: 0} = StateKeeperReads.sensor_reads()[:ci]
    assert [%{id: 1}] = StateKeeperReads.ci_runs()
  end

  test "a Gitea that fails twice in a row shows on the Owner's list as an unreachable Sensor", %{
    loop: loop
  } do
    for _read <- 1..2 do
      :ok = Twin.fail_board(:org_repos, 500)
      assert {:ok, {:shutdown, _why}} = tick(loop)
    end

    {:ok, items} = StateKeeper.to_do(:owner)
    assert "the CI Sensor cannot read" in Enum.map(items, & &1.waits_on)
  end

  # The run `id` of the workflow PR QA, which started at `at`.
  defp run(id, at, jobs), do: Twin.ci_run("conductor", id, "pr-qa.yml", at, jobs)

  # A job that waited `wait` seconds from the start of its run, and ran `took` seconds.
  defp job(name, wait, took), do: %{name: name, wait: wait, took: took}

  defp clock(at), do: :ok = StopsPass.run(DateTime.from_unix!(at))

  defp read(loop) do
    assert tick(loop) == {:ok, :normal}
    :ok
  end

  # Ticks the loop once, and waits until the StateKeeper has the Facts of the read.
  defp tick(loop) do
    result = Periodic.Test.sync_tick(loop, 10_000)
    _state = :sys.get_state(loop)
    _state = :sys.get_state(StateKeeper)
    result
  end
end
