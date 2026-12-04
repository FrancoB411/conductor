defmodule Conductor.Features.Conductor188Test do
  # dendral/conductor#188: Conductor runs as a release of MIX_ENV=prod, and the standby migrates before its smoke test.
  # Each Deploy scenario has its own Deploy home (test/support/deploy_world.ex). Blue is the real Lock and Deploy of
  # this VM; the build, the migration and the server of Green are the stand-ins of config/test.exs
  # (test/fixtures/shell/deploy/): the migration records the commit whose migration ran, and the server records what
  # it found when it started. The real release runs on the workstation, which the smoke line of the Card checks.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config, start the named Lock and Deploy, and change env vars.
  use Cabbage.Feature, async: false, file: "conductor-188.feature"

  alias Conductor.Adapters.Shell
  alias Conductor.BoardActions
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Tester

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tmp = Path.join(System.tmp_dir!(), "conductor-188-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, board} = BoardActions.start_board()
    {:ok, Map.put(board, :tmp, tmp)}
  end

  # Blue: the real Lock and Deploy of this VM at commit A, with a work that the test sees.
  defp start_blue(tmp) do
    world = DeployWorld.home(tmp)
    test = self()
    DeployWorld.configure(world, "blue")
    work = %{id: :work_of_a, start: {Agent, :start_link, [fn -> :a end, [name: :work_of_a]]}}

    start_supervised!(
      Deploy.Supervisor.child_spec(work: [work], stop: &send(test, {:stopped, &1}))
    )

    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Blue holds no lock")
    world
  end

  defp read(world, name), do: File.read!(Path.join(world.home, name))

  defp green_holds(world, b) do
    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{b}" end,
      "Green holds no lock"
    )
  end

  # Scenario: A merge with a new migration goes live

  defgiven ~r/^a merge to master that adds a column\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    {:ok, %{world: world, b: DeployWorld.commit(world, "MIGRATION")}}
  end

  defwhen ~r/^Conductor deploys it on the standby\z/, _, %{world: world, b: b} do
    green_holds(world, b)
    :ok
  end

  defthen ~r/^the standby runs the migration, passes its smoke test and takes the lock\z/,
          _,
          %{world: world, b: b} do
    # The migration of B ran before Green started, so its smoke test ran on the new schema.
    assert read(world, "green.migrated") == "#{b}\n"
    assert read(world, "green.found") == "#{b}\n"
    assert Tester.read("green") == %{commit: b, result: :ok}

    # The build log names the steps in order: the build, then the migration.
    log = read(world, "build-green.log")
    [_, after_build] = String.split(log, "the stand-in build passed", parts: 2)
    assert after_build =~ "the stand-in migration passed"

    assert DeployWorld.held?(world)
    refute File.exists?(Path.join(world.home, "deploy-failed"))
    assert_receive {:stopped, 0}
  end

  # Scenario: A failed smoke test after a migration leaves the running copy working

  defgiven ~r/^a merge whose migration adds a column and whose smoke test fails\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    {:ok, %{world: world, b: DeployWorld.commit(world, ["MIGRATION", "SMOKE_FAILS"])}}
  end

  defwhen ~r/^the deploy stops\z/, _, %{world: world} do
    failed = Path.join(world.home, "deploy-failed")
    DeployWorld.eventually(fn -> File.exists?(failed) end, "no Deploy failed")
    :ok
  end

  defthen ~r/^the running copy keeps serving on the migrated database, and deploy-failed names the commit\z/,
          _,
          %{world: world, b: b} do
    # The migration of B changed the one database, and Blue keeps the lock and its work on it.
    assert read(world, "green.migrated") == "#{b}\n"
    assert DeployWorld.lock_status() == :holding
    assert DeployWorld.lock_line(world) == "blue #{world.a}"
    assert Agent.get(:work_of_a, & &1) == :a
    refute_received {:stopped, _code}
    refute Shell.alive?(DeployWorld.copy_pid(world.home, "green"))

    [commit, error] = String.split(read(world, "deploy-failed"), "\n", parts: 2)
    assert commit == b
    assert error =~ "the smoke test failed"
  end

  # Scenario: An unsafe migration fails CI

  defgiven ~r/^a pull request whose migration drops a column with no explicit marker\z/,
           _,
           _ctx do
    flunk("PENDING: excellent_migrations is not fetched yet")
  end

  defwhen(~r/^CI runs\z/, _, _ctx, do: :ok)

  defthen(~r/^the migration check fails and names the migration and the rule\z/, _, _ctx, do: :ok)

  # Scenario: No dev-only code runs in the live copy

  defgiven ~r/^the running copy of Conductor\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    b = DeployWorld.commit(world, "b.txt")
    green_holds(world, b)
    {:ok, %{world: world}}
  end

  defwhen ~r/^the Owner reads its environment\z/, _, %{world: world} do
    deploy = Config.Reader.read!("config/config.exs", env: :prod)[:conductor][Deploy]
    prod = Config.Reader.read!("config/config.exs", env: :prod)
    {:ok, %{env: read(world, "green.env"), deploy: deploy, prod: prod}}
  end

  defthen ~r/^it is a release of MIX_ENV=prod, and the code reloader and the repo status check are not in it\z/,
          _,
          %{env: env, deploy: deploy, prod: prod} do
    # The Deploy started Green with MIX_ENV=prod and the server of the release on.
    assert env == "prod true\n"

    # The real Deploy builds a release, migrates with it, and starts it: no `mix phx.server`.
    assert ~w(mix release --overwrite) in deploy[:build]

    assert deploy[:migrate] == [
             "_build/prod/rel/conductor/bin/conductor",
             "eval",
             "Conductor.Release.migrate()"
           ]

    assert deploy[:server] == ~w(_build/prod/rel/conductor/bin/conductor start)

    # MIX_ENV=prod turns off the code reloader, and the endpoint plugs the repo status check only with it.
    endpoint = prod[:conductor][ConductorWeb.Endpoint]
    refute endpoint[:code_reloader]
    refute endpoint[:debug_errors]
    refute prod[:conductor][:dev_routes]
    assert plugs_only_when_code_reloading?(Phoenix.Ecto.CheckRepoStatus)
    assert plugs_only_when_code_reloading?(Phoenix.CodeReloader)
  end

  # True when lib/conductor_web/endpoint.ex plugs `module` only inside `if code_reloading? do`.
  defp plugs_only_when_code_reloading?(module) do
    {:ok, ast} = "lib/conductor_web/endpoint.ex" |> File.read!() |> Code.string_to_quoted()
    plugs(ast, false) |> Enum.filter(&(elem(&1, 0) == module)) |> Enum.map(&elem(&1, 1)) == [true]
  end

  defp plugs({:if, _, [{:code_reloading?, _, _}, [do: body]]}, _inside), do: plugs(body, true)

  defp plugs({:plug, _, [{:__aliases__, _, parts} | _]}, inside),
    do: [{Module.concat(parts), inside}]

  defp plugs({_form, _meta, args}, inside) when is_list(args),
    do: Enum.flat_map(args, &plugs(&1, inside))

  defp plugs(list, inside) when is_list(list), do: Enum.flat_map(list, &plugs(&1, inside))
  defp plugs({left, right}, inside), do: plugs(left, inside) ++ plugs(right, inside)
  defp plugs(_leaf, _inside), do: []
end
