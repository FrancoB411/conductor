defmodule Conductor.Features.Conductor109Test do
  # dendral/conductor#109: the copy that takes the lock runs the migrations, before it starts its work. So a standby
  # that fails its smoke test leaves the database as the running copy knows it. Each scenario has its own Deploy home
  # (test/support/deploy_world.ex) and the SQLite file in it, which Blue and Green share. Blue is the test
  # process, which holds the lock and reads the file; Green is the real Lock of this VM, the standby of commit B.
  # Commit B adds a real migration (test/support/deploy_world/migration.ex), which Green runs on the shared file.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config and start the named Lock.
  use Cabbage.Feature, async: false, file: "conductor-109.feature"

  alias Conductor.Adapters.Shell
  alias Conductor.BoardActions
  alias Conductor.DeployPage
  alias Conductor.DeployWorld
  alias Conductor.DeployWorld.Migration
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Tester

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tmp = Path.join(System.tmp_dir!(), "conductor-109-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, board} = BoardActions.start_board()
    {:ok, Map.put(board, :tmp, tmp)}
  end

  # The shared SQLite file of the home, as the running copy at commit A knows it: one table of A, with one row.
  defp schema_of_a(db) do
    query!(db, "CREATE TABLE a_items (id INTEGER PRIMARY KEY, name TEXT)")
    query!(db, "INSERT INTO a_items (name) VALUES ('of A')")
  end

  defp query!(db, sql), do: Ecto.Adapters.SQL.query!(db, sql, []).rows

  defp tables(db),
    do: db |> query!("SELECT name FROM sqlite_master WHERE type = 'table'") |> List.flatten()

  # The versions of the migrations that ran on the shared file.
  defp versions(db) do
    if "schema_migrations" in tables(db),
      do: db |> query!("SELECT version FROM schema_migrations") |> List.flatten(),
      else: []
  end

  # Green: the real Lock of this VM, the standby of B with the work `work`. Its page answers `status`; the smoke test
  # tries a page that fails again until its time ends, so a failing page gets 1 s.
  defp start_green(%{world: world, b: b, db: db}, status, work) do
    port = DeployPage.serve(status)

    DeployWorld.configure(world, "green",
      standby: b,
      ports: %{"blue" => 1, "green" => port},
      smoke_secs: if(status == 200, do: 30, else: 1),
      migrate: [migrations: [{Migration.version(), Migration}], dynamic_repo: db, log: false]
    )

    test = self()

    start_supervised!(Deploy.Supervisor.child_spec(work: work, stop: &send(test, {:stopped, &1})))
  end

  defgiven ~r/^commit B adds a migration\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    db = world.db
    schema_of_a(db)
    b = DeployWorld.commit(world, "b.txt")
    DeployWorld.check_out(world, "green", b)
    blue = DeployWorld.hold_lock(world, "blue", world.a)
    {:ok, %{world: world, db: db, b: b, blue: blue}}
  end

  # Scenario: A failed smoke test changes nothing

  defwhen ~r/^the standby of B fails its smoke test\z/, _, ctx do
    start_green(ctx, 500, [])
    assert_receive {:stopped, 1}, 20_000
    assert %{commit: b, result: {:error, _why}} = Tester.read("green")
    assert b == ctx.b
    :ok
  end

  defthen ~r/^the database has no migration of B, and the running copy keeps working\z/,
          _,
          %{world: world, db: db} do
    assert versions(db) == []
    refute "b_items" in tables(db)

    # The build of the Deploy migrates nothing either. This test runs the stand-in build of config/test.exs, so it
    # reads the build that a real copy runs, in config/config.exs: no step migrates. Until conductor#109 its last step
    # was `mix ecto.migrate`, and this assert failed.
    build = Config.Reader.read!("config/config.exs", env: :dev)[:conductor][Deploy][:build]
    refute Enum.any?(build, fn step -> Enum.any?(step, &(is_binary(&1) and &1 =~ "migrate")) end)

    # Blue keeps the lock at commit A, and reads and writes its table.
    assert DeployWorld.lock_status() == :failed
    assert DeployWorld.held?(world)
    assert DeployWorld.lock_line(world) == "blue #{world.a}"
    query!(db, "INSERT INTO a_items (name) VALUES ('of A, after the Deploy')")
    assert length(query!(db, "SELECT name FROM a_items")) == 2
  end

  # Scenario: A passed hand-over migrates

  defwhen ~r/^the standby of B takes the lock\z/, _, %{db: db, blue: blue} = ctx do
    test = self()

    # The work of Green: it tells the test the migrations that it finds when it starts.
    work = %{
      id: :work_of_b,
      start: {Agent, :start_link, [fn -> send(test, {:work_started, versions(db)}) end]}
    }

    start_green(ctx, 200, [work])
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :waiting end, "Green did not pass")

    # Green passed its smoke test, and waits for the lock: the database is still as Blue knows it.
    assert versions(db) == []
    refute "b_items" in tables(db)

    :ok = Shell.unlock(blue)
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Green holds no lock")
    :ok
  end

  defthen ~r/^it runs the migration before it starts its work\z/, _, %{world: world, db: db, b: b} do
    assert_receive {:work_started, [version]}
    assert version == Migration.version()
    assert "b_items" in tables(db)
    assert DeployWorld.lock_line(world) == "green #{b}"
  end
end
