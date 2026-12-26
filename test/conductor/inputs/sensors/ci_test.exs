defmodule Conductor.Inputs.Sensors.CITest do
  @moduledoc "The CI Sensor and its reads through the Gitea Adapter (conductor#670), against the Gitea twin."

  # Not async: the StateKeeper is a named process, and the test changes the Git host in the app's config.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Actions
  alias Conductor.Adapters.GitHost.Gitea.Cassette
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.CI
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Plug.Conn
  alias Req.Test

  doctest Actions

  @now 1_798_227_000

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
    _org = Twin.new_org()
    :ok = StopsPass.run(DateTime.from_unix!(@now))
  end

  defp job(name \\ "lint"), do: %{name: name, wait: 5, took: 60}
  defp run(id, at, jobs), do: Twin.ci_run("app", id, "pr-qa.yml", at, jobs)
  defp ids, do: Enum.map(StateKeeperReads.ci_runs(), & &1.id)

  test "Many: each read goes on with older runs, until the StateKeeper holds the runs of 7 days" do
    # 90 runs, one each hour, and two that are older than 7 days.
    for n <- 1..90, do: run(n, @now - (91 - n) * 3600, [job()])

    Cassette.with_page_size(10, fn ->
      # A page of 10 runs: each read takes the newest page, and the page after the runs that the StateKeeper holds.
      reads = for _read <- 1..9, do: {CI.read(), length(ids())}
      assert reads == for(n <- 1..9, do: {:ok, n * 10})
      assert hd(ids()) == 90
      run(91, @now - 60, [job()])
      assert CI.read() == :ok
      assert hd(ids()) == 91
    end)
  end

  test "Boundaries: one read takes at most 40 runs, and at most 200 jobs in whole runs" do
    for n <- 1..45, do: run(n, @now - 60 * (46 - n), [job()])
    assert CI.read() == :ok
    assert ids() == Enum.to_list(45..6//-1)

    for n <- 46..75, do: run(n, @now - 76 + n, for(j <- 1..9, do: job("j#{j}")))
    assert CI.read() == :ok
    # 22 runs of 9 jobs are 198 jobs.
    assert ids() == Enum.to_list(75..54//-1) ++ Enum.to_list(45..6//-1)
  end

  test "Many: the jobs of a run come page by page, and a last page that is full ends at an empty one" do
    names = for n <- 1..4, do: "j#{n}"
    run(1, @now - 60, Enum.map(names, &job/1))

    Cassette.with_page_size(2, fn -> assert CI.read() == :ok end)
    assert [%{jobs: jobs}] = StateKeeperReads.ci_runs()
    assert Enum.map(jobs, & &1.name) == names
  end

  test "Interfaces: a page of runs that repeats the first page gives each run once" do
    # A run that starts between the two calls moves the runs of page 1 to page 2.
    Cassette.with_page_size(2, fn ->
      run(0, @now - 90, [job()])
      run(1, @now - 60, [job()])
      assert CI.read() == :ok

      test = self()
      Test.stub(Gitea, &repeated(&1, test))
      assert Route.cassette(fn -> CI.read() end) == :ok
    end)

    assert ids() == [2, 1, 0]
    # The second read asked for both pages, and read the jobs of the run once.
    assert_received {:page, "1"}
    assert_received {:page, "2"}
    assert_received :jobs
    refute_received :jobs
  end

  # A Gitea whose every page of runs holds the run 2. It tells `test` of each read of the runs and of the jobs.
  defp repeated(conn, test) do
    conn = Conn.fetch_query_params(conn)

    {status, body} =
      conn.path_info |> Enum.drop(3) |> repeated_answer(conn.query_params["page"], test)

    conn |> Conn.put_status(status) |> Test.json(body)
  end

  defp repeated_answer([_org, "repos"], _page, _test), do: {200, [%{"name" => "app"}]}

  defp repeated_answer([_org, _repo, "actions", "runs"], page, test) do
    send(test, {:page, page})
    at = DateTime.to_iso8601(DateTime.from_unix!(@now - 30))
    run = %{"id" => 2, "path" => "a.yml", "status" => "completed", "created_at" => at}
    {200, %{"workflow_runs" => [run], "total_count" => 2}}
  end

  defp repeated_answer([_org, _repo, "actions", "runs", "2", "jobs"], _page, test) do
    send(test, :jobs)
    {200, %{"jobs" => [%{"name" => "lint", "status" => "completed"}], "total_count" => 1}}
  end

  defp repeated_answer(_workflow_file, _page, _test), do: {404, %{"message" => "not found"}}

  test "a run that goes on is read again until it is over, and a run that starts again too" do
    run(1, @now - 60, [%{name: "lint", status: "in_progress", started: @now - 50}])
    assert CI.read() == :ok

    assert [%{over?: false, jobs: [%{status: :running, started_at: started, ended_at: nil}]}] =
             StateKeeperReads.ci_runs()

    assert started == @now - 50

    run(1, @now - 60, [job()])
    assert CI.read() == :ok
    assert [%{over?: true, jobs: [%{status: :done}]}] = StateKeeperReads.ci_runs()

    run(1, @now - 60, [%{name: "lint", status: "waiting", attempt: 2}])
    assert CI.read() == :ok

    assert [%{over?: false, jobs: [%{status: :blocked, again?: true}]}] =
             StateKeeperReads.ci_runs()
  end

  test "each job names its workflow and the jobs that it needs; a workflow with no file leaves them unknown" do
    text = """
    name: PR QA
    jobs:
      image: {}
      laws: {needs: image, strategy: {matrix: {part: [1, 2]}}}
    """

    :ok = Twin.commit_file("app", ".gitea/workflows/pr-qa.yml", text)
    run(1, @now - 60, [job("image"), job("laws (1)"), job("new")])
    :ok = Twin.ci_run("app", 2, "gone.yml", @now - 50, [job("a")])
    assert CI.read() == :ok

    assert [%{workflow: "gone.yml", jobs: [%{needs: :unknown}]}, %{workflow: "PR QA"} = run] =
             StateKeeperReads.ci_runs()

    assert Enum.map(run.jobs, & &1.needs) == [[], ["image"], :unknown]
  end

  test "Zero: a run that a person deleted between the two reads has no jobs, and counts as over" do
    run(1, @now - 60, [job()])
    :ok = Twin.fail_repo("app", :run_jobs, 404)
    assert CI.read() == :ok
    assert [%{id: 1, over?: true, jobs: []}] = StateKeeperReads.ci_runs()
  end

  test "Exceptions: a Gitea error of any read sends no Fact, and the read gives the error" do
    run(1, @now - 60, [job()])

    for route <- [:repo_runs, :run_jobs, :contents] do
      :ok = Twin.fail_repo("app", route, 500)

      assert capture_log(fn -> assert {:error, "Gitea answered 500" <> _} = CI.read() end) =~
               "The CI Sensor could not read"

      assert ids() == []
    end

    assert CI.read() == :ok
    assert ids() == [1]
  end

  test "before the first Clock Fact the StateKeeper keeps no run, and the next read gets it again" do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    run(1, @now - 60, [job()])
    assert CI.read() == :ok
    assert ids() == []

    :ok = StopsPass.run(DateTime.from_unix!(@now))
    assert CI.read() == :ok
    assert ids() == [1]
  end

  test "an archived repo, and one with no Actions, is not read" do
    refute Actions.on?(%{"has_actions" => false})
    refute Actions.on?(%{"has_actions" => true, "archived" => true})
    assert Actions.on?(%{"has_actions" => true, "archived" => false})
  end

  test "a time that Gitea writes wrong, or leaves out, is no time" do
    for time <- [nil, "", "1970-01-01T00:00:00Z"],
        do: assert(%{started_at: nil} = Actions.job(%{"name" => "a", "started_at" => time}))
  end
end
