defmodule Conductor.Features.Conductor40Test do
  # dendral/conductor#40: Conductor deploys each new master commit on Blue or Green, smoke tests it, and hands over the
  # lock. Each scenario has its own Deploy home in a temporary folder (test/support/deploy_world.ex): the remote of
  # master, the clone, the two worktrees and the lock file. The real Lock and Deploy run in this VM; the build and the
  # server of a copy that a Deploy starts are the stand-ins of config/test.exs, and "Blue" is the test process when a
  # scenario needs only its lock.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config, start the named Lock and Deploy, and restart the StateKeeper.
  use Cabbage.Feature, async: false, file: "conductor-40.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.Adapters.Shell
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.DeployPage
  alias Conductor.DeployWorld
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Tester
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StartCommand
  alias Conductor.StateKeeperReads

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  # The Oban of Green in the scenario "One copy only runs the reconcile during a Deploy".
  @green_oban Conductor.Features.Conductor40Test.GreenOban

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tmp = Path.join(System.tmp_dir!(), "conductor-40-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, board} = BoardActions.start_board()
    {:ok, Map.put(board, :tmp, tmp)}
  end

  # Blue: the real Lock and Deploy of this VM, with the work of a copy: the check of Deploy. The stop of the copy
  # tells the test.
  defp start_blue(world) do
    test = self()
    DeployWorld.configure(world, "blue")
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Blue holds no lock")
  end

  # Scenario: A merge goes live with no hand step

  defgiven ~r/^Blue holds the lock and runs commit A of master\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)

    # The one database of both copies: Blue runs with DATABASE_PATH, and the copy that a Deploy starts gets it.
    database = Path.join(world.home, "conductor.db")
    old = System.get_env("DATABASE_PATH")
    System.put_env("DATABASE_PATH", database)

    on_exit(fn ->
      if old, do: System.put_env("DATABASE_PATH", old), else: System.delete_env("DATABASE_PATH")
    end)

    start_blue(world)
    assert DeployWorld.lock_line(world) == "blue #{world.a}"
    {:ok, %{world: world}}
  end

  # The check of Blue's Deploy reads master on the Poller, every 100 ms in the tests.
  defwhen ~r/^commit B reaches master\z/, _, %{world: world} do
    {:ok, %{b: DeployWorld.commit(world, "b.txt")}}
  end

  defthen ~r/^Green runs commit B and holds the lock, and Blue has stopped\z/, _, %{
    world: world,
    b: b
  } do
    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{b}" end,
      "Green holds no lock"
    )

    assert DeployWorld.held?(world)
    assert Shell.head(Path.join(world.home, "green")) == {:ok, b}
    assert Shell.alive?(DeployWorld.copy_pid(world.home, "green"))

    # Green uses the database of Blue (test/fixtures/shell/deploy/copy writes the DATABASE_PATH it got).
    assert File.read!(Path.join(world.home, "green.database")) ==
             System.get_env("DATABASE_PATH") <> "\n"

    # Blue stopped its work, and ended itself.
    assert_received {:stopped, 0}
    assert DynamicSupervisor.which_children(:conductor_deploy_work) == []
  end

  # Scenario: One copy only runs the reconcile during a Deploy

  defgiven ~r/^Blue holds the lock and Green is the standby for commit B\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    b = DeployWorld.commit(world, "b.txt")
    DeployWorld.check_out(world, "green", b)
    port = DeployPage.serve()
    DeployWorld.configure(world, "green", standby: b, ports: %{"blue" => 1, "green" => port})
    blue = DeployWorld.hold_lock(world, "blue", world.a)
    {:ok, %{world: world, b: b, blue: blue}}
  end

  defwhen ~r/^Green starts and runs its smoke test\z/, _, %{b: b} do
    test = self()

    # The work of Green: a reconcile that tells the test when it starts, and an Oban of its own, which runs Commands.
    reconcile = %{
      id: :reconcile,
      start: {Agent, :start_link, [fn -> send(test, :reconcile_started) end]}
    }

    oban = {Oban, Keyword.merge(Application.fetch_env!(:conductor, Oban), name: @green_oban)}

    start_supervised!(
      Deploy.Supervisor.child_spec(work: [reconcile, oban], stop: &send(test, {:stopped, &1}))
    )

    DeployWorld.eventually(fn -> Tester.read("green") != nil end, "Green ran no smoke test")
    assert Tester.read("green") == %{commit: b, result: :ok}
    :ok
  end

  defthen ~r/^Green runs no reconcile and no Command until Blue lets go of the lock\z/,
          _,
          %{world: world, b: b, blue: blue} do
    # The Lock tries to take the lock every 50 ms in the tests.
    refute_receive :reconcile_started, 300
    assert DeployWorld.lock_status() == :waiting
    # No Oban of Green runs, so no Command runs there.
    assert Oban.whereis(@green_oban) == nil
    assert DeployWorld.lock_line(world) == "blue #{world.a}"

    :ok = Shell.unlock(blue)
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Green holds no lock")
    assert_received :reconcile_started
    assert is_pid(Oban.whereis(@green_oban))
    assert DeployWorld.lock_line(world) == "green #{b}"
  end

  # Scenario Outline: A failed Deploy keeps the old copy working

  defwhen ~r/^commit B reaches master and its (?<step>build|smoke test) fails\z/,
          %{step: step},
          %{world: world} do
    file = if step == "build", do: "BUILD_FAILS", else: "SMOKE_FAILS"
    b = DeployWorld.commit(world, file)
    failed = Path.join(world.home, "deploy-failed")
    DeployWorld.eventually(fn -> File.exists?(failed) end, "no Deploy failed")
    {:ok, %{b: b, step: step}}
  end

  defthen ~r/^Blue keeps the lock at commit A, Green has stopped, and commit B is recorded as failed\z/,
          _,
          %{world: world, b: b, step: step} do
    assert DeployWorld.lock_status() == :holding
    assert DeployWorld.held?(world)
    assert DeployWorld.lock_line(world) == "blue #{world.a}"
    refute_received {:stopped, _code}

    green = DeployWorld.copy_pid(world.home, "green")
    if step == "build", do: assert(green == nil), else: refute(Shell.alive?(green))

    [commit, error] =
      String.split(File.read!(Path.join(world.home, "deploy-failed")), "\n", parts: 2)

    assert commit == b
    expected = if step == "build", do: "failed with exit 1", else: "the smoke test failed"
    assert error =~ expected
  end

  defthen ~r/^Conductor does not deploy commit B again\z/, _, %{world: world, b: b} do
    log = Path.join(world.home, "build-green.log")
    before = File.read!(log)
    # Many checks of the Poller read master at B in this time; none starts a Deploy.
    changed = fn -> if File.read!(log) == before, do: {:error, "no new Deploy"}, else: :ok end

    assert Conductor.Runtime.Poller.wait_until(changed, every: 50, limit: 500) ==
             {:error, "no new Deploy"}

    assert %{job: nil} = :sys.get_state(Deploy.Check)
    assert File.read!(Path.join(world.home, "deploy-failed")) =~ ~r/\A#{b}\n/
  end

  # Scenario: The new copy knows every Card at once

  defgiven ~r/^a Card in Review, and Blue holds the lock\z/, _, %{card: card, tmp: tmp} do
    Fake.move(card, "Review")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)

    # A Card in Review passed the code review of its newest commit (conductor#630): the review comes before Review.
    # The reconcile cancels the merge, so the Card stays in Review, and Blue does not merge it (conductor#652).
    :ok =
      Fake.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "c0ffee1", "v1:inputs"))
      )

    :ok = reconcile_holding_merge(card)
    assert StateKeeperReads.stage(card) == :review
    world = DeployWorld.home(tmp)
    DeployWorld.configure(world, nil)
    blue = DeployWorld.hold_lock(world, "blue", world.a)
    {:ok, %{world: world, blue: blue, starts: FakeAISession.starts()}}
  end

  defwhen ~r/^Green takes the lock after a Deploy\z/, _, %{world: world, blue: blue} do
    # Blue's work stops; Green starts with the work of a copy and waits for the lock.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

    on_exit(fn ->
      {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    end)

    DeployWorld.configure(world, "green")
    test = self()

    start_supervised!(
      Deploy.Supervisor.child_spec(work: [StateKeeper], stop: &send(test, {:stopped, &1}))
    )

    # The Lock tries to take the lock every 50 ms in the tests; Blue holds it.
    refute_receive {:stopped, _code}, 200
    assert DeployWorld.lock_status() == :waiting
    assert Process.whereis(StateKeeper) == nil

    :ok = Shell.unlock(blue)
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Green holds no lock")
    :ok
  end

  defthen ~r/^the StateKeeper of Green gives the Card's Stage at its first reconcile, and no Command runs again\z/,
          _,
          %{card: card, starts: starts} do
    # Green's StateKeeper starts with no Card, and reads each Card from Gitea at its first reconcile (conductor#545).
    assert StateKeeperReads.facts(card) == %{}
    :ok = Board.read_all()
    assert StateKeeperReads.stage(card) == :review

    # The first walk publishes the Card's Event, and ObanUniqueJob drops each Command that Blue ran: none runs again.
    # The walk may pick a Command that Blue never ran, such as the merge of the green Card.
    ran = ran_jobs(card)
    Oban.drain_queue(queue: :default)
    assert ran_jobs(card) -- ran == Enum.uniq(ran_jobs(card) -- ran)
    assert MapSet.disjoint?(MapSet.new(ran_jobs(card) -- ran), MapSet.new(ran))
    assert FakeAISession.starts() == starts
  end

  # Each Command of `card` that ran, by its name and fingerprint, the key of ObanUniqueJob.
  defp ran_jobs(card),
    do:
      for(
        %Oban.Job{state: "completed", args: %{"card" => ^card} = args} <-
          Conductor.Runtime.Storage.Repo.all(Oban.Job),
        do: {args["command"], args["fingerprint"]}
      )

  # Scenario: The start command starts no second copy

  defgiven ~r/^Blue holds the lock\z/, _, %{tmp: tmp} do
    start = StartCommand.home(tmp)
    world = %{home: Path.join(start.home, "conductor")}
    DeployWorld.configure(world, nil)
    blue = DeployWorld.hold_lock(world, "blue", start.master)
    {:ok, %{start: start, world: world, blue: blue}}
  end

  defwhen ~r/^the Owner runs make start\z/, _, %{start: start} do
    StartCommand.env_file(start, ["GITEA_TOKEN=read-x"])
    {out, code} = StartCommand.run(start)
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^the start command says that Blue works at commit A, and starts no copy\z/,
          _,
          %{start: start, world: world, out: out, code: code} do
    assert code == 0, out
    assert out =~ "start: blue works at commit #{String.slice(start.master, 0, 7)}"
    refute File.exists?(start.tmux_log)
    refute File.exists?(start.mix_log)
    refute File.exists?(Path.join(world.home, "blue"))
    assert DeployWorld.held?(world)
  end

  # The board reconcile, with each merge of `card` cancelled before ObanUniqueJob runs it: the Card stays in Review
  # with no merge (conductor#652).
  defp reconcile_holding_merge(card) do
    :ok = Board.read_all()
    :ok = CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    :ok
  end
end
