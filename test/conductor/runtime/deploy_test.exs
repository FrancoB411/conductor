defmodule Conductor.Runtime.DeployTest do
  @moduledoc """
  Deploy (lib/conductor/runtime/deploy.ex and deploy/, conductor#40): its decision, its pure parts, the work that
  starts only after the lock, the one database of both copies, and the bound of the Deploy files.
  """

  # Not async: some tests change the Deploy config, which the named Lock and Deploy read.
  use ExUnit.Case, async: false

  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Standby
  alias Conductor.StartCommand

  doctest Decision
  doctest Copy

  @moduletag :tmp_dir

  describe "decide/2" do
    test "gives idle, skip or deploy for each set of inputs" do
      cases = [
        {%{running: "a", failed: nil, job: nil}, "a", :idle},
        {%{running: "a", failed: "a", job: nil}, "a", :idle},
        {%{running: "a", failed: "b", job: nil}, "b", :skip},
        {%{running: "a", failed: nil, job: "b"}, "b", :skip},
        {%{running: "a", failed: "b", job: "c"}, "d", :skip},
        {%{running: "a", failed: "b", job: nil}, "c", {:deploy, "c"}},
        {%{running: "a", failed: nil, job: nil}, "b", {:deploy, "b"}}
      ]

      for {known, master, decision} <- cases,
          do: assert(Decision.decide(known, master) == decision)
    end
  end

  describe "the work" do
    test "the app starts the StateKeeper, Oban and the Pollers under the work, never beside it" do
      ids =
        for {id, _pid, _type, _modules} <- Supervisor.which_children(Conductor.Supervisor), do: id

      assert Conductor.WorkSupervisor in ids
      refute Conductor.Runtime.StateKeeper in ids
      refute Oban in ids
      refute Conductor.Runtime.Poller in ids

      work =
        for {id, _pid, _type, _modules} <- Supervisor.which_children(Conductor.WorkSupervisor),
            do: id

      assert Conductor.Runtime.StateKeeper in work
      assert Oban in work
    end

    test "a copy starts no work and no Deploy until it holds the lock", %{tmp_dir: tmp} do
      world = DeployWorld.home(tmp)
      DeployWorld.configure(world, "green")
      blue = DeployWorld.hold_lock(world, "blue", world.a)
      test = self()
      work = [%{id: :work, start: {Agent, :start_link, [fn -> send(test, :work_started) end]}}]

      start_supervised!(
        Deploy.Supervisor.child_spec(work: work, stop: &send(test, {:stopped, &1}))
      )

      refute_receive :work_started, 200
      assert DeployWorld.lock_status() == :waiting
      assert DynamicSupervisor.which_children(:conductor_deploy_work) == []
      refute_received :work_started

      :ok = Conductor.Adapters.Shell.unlock(blue)
      DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "no lock")
      assert_received :work_started
    end

    test "no copy takes no lock and deploys nothing: its work is the work of the app, as it is" do
      assert Copy.current() == nil
      work = [%{id: :work, start: {Agent, :start_link, [fn -> :ok end]}}]

      assert %{id: Conductor.WorkSupervisor, start: {Supervisor, :start_link, [^work, _opts]}} =
               Deploy.Supervisor.child_spec(work: work, stop: &System.stop/1)
    end
  end

  describe "the one database" do
    test "DATABASE_PATH sets the database of a copy in dev, and CONDUCTOR_COPY and CONDUCTOR_STANDBY the copy" do
      config =
        StartCommand.config(%{
          "DATABASE_PATH" => "/home/u/conductor/conductor.db",
          "CONDUCTOR_COPY" => "green",
          "CONDUCTOR_STANDBY" => "abc"
        })

      assert config[Conductor.Runtime.Storage.Repo][:database] == "/home/u/conductor/conductor.db"
      assert config[Deploy][:copy] == "green"
      assert config[Deploy][:standby] == "abc"
    end

    test "with no DATABASE_PATH, dev keeps the database of the clone, and is no copy" do
      config = StartCommand.config(%{})
      assert config[Conductor.Runtime.Storage.Repo][:database] =~ "conductor_dev.db"
      assert config[Deploy][:copy] == nil
    end

    test "the standby migrates the one database in its build, before its server starts and runs its smoke test" do
      deploy = Config.Reader.read!("config/config.exs", env: :dev)[:conductor][Deploy]
      assert List.last(deploy[:build]) == ~w(mix ecto.migrate)
      assert deploy[:server] == ~w(mix phx.server)
      assert deploy[:ports] == %{"blue" => 4011, "green" => 4012}
    end
  end

  defp deploy_files(world),
    do: Enum.sort(File.ls!(world.home) -- ~w(blue green repo lock green.pid))

  describe "the Deploy files" do
    test "each Deploy writes its files new, so the home holds one build log and one smoke result for each copy",
         %{tmp_dir: tmp} do
      world = DeployWorld.home(tmp)
      DeployWorld.configure(world, "blue")

      # Each commit keeps the files of the commits before it: two smoke tests fail, then a build fails.
      [first, second] =
        for name <- ~w(SMOKE_FAILS SMOKE_FAILS_AGAIN) do
          sha = DeployWorld.commit(world, name)
          assert {:error, "the smoke test failed: " <> _} = Standby.deploy("green", sha)
          sha
        end

      refute File.read!(Copy.build_log("green")) =~ first
      assert File.read!(Copy.build_log("green")) =~ ~r/\ADeploy of #{second} in green/
      # The stand-in copy writes its own pid file for the tests (test/fixtures/shell/deploy/copy).
      assert deploy_files(world) == ["build-green.log", "smoke-green"]

      third = DeployWorld.commit(world, "BUILD_FAILS")
      assert {:error, why} = Standby.deploy("green", third)
      assert why =~ "build failed with exit 1"
      refute File.read!(Copy.build_log("green")) =~ second
      assert deploy_files(world) == ["build-green.log"]
    end
  end
end
