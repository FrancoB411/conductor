defmodule Conductor.Runtime.Deploy.NewerCommitTest do
  @moduledoc """
  A newer master commit stops a Deploy that runs (conductor#214): the parts of the Deploy job stop at their next step,
  and a Deploy stopped on its smoke wait stops its standby and leaves the Deploy files in their bounds. Each test runs
  on a Deploy home in a temporary folder (test/support/deploy_world.ex).
  """

  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.Deploy.Standby

  @moduletag :tmp_dir

  defp blue(tmp) do
    world = DeployWorld.home(tmp)
    DeployWorld.configure(world, "blue")
    world
  end

  defp log(world), do: File.read!(Path.join(world.home, "build-green.log"))

  describe "the Deploy job" do
    test "a build whose master moved runs no step, and says why in its build log", %{tmp_dir: tmp} do
      world = blue(tmp)
      b = DeployWorld.commit(world, "b.txt")

      assert Standby.start("green", b, fn -> true end) == :stopped
      assert Shell.head(Path.join(world.home, "green")) == {:ok, world.a}
      assert log(world) =~ "master moved to a newer commit: this Deploy stops"
      assert DeployWorld.copy_pid(world.home, "green") == nil
    end

    test "a smoke test that passed gives :stopped when master moved, so the standby never takes the lock",
         %{tmp_dir: tmp} do
      world = blue(tmp)
      b = DeployWorld.commit(world, "b.txt")
      {:ok, pid} = Standby.start("green", b, fn -> false end)

      assert Standby.smoke("green", b, pid, fn -> true end) == :stopped
      Shell.stop(pid)
    end
  end

  describe "the check" do
    test "a Deploy stopped on its smoke wait stops its standby, and its files keep their bounds",
         %{tmp_dir: tmp} do
      world = blue(tmp)
      test = self()
      start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
      DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "no lock")

      # The standby of B waits in its smoke test.
      b = DeployWorld.commit(world, "SMOKE_WAITS")

      DeployWorld.eventually(
        fn ->
          match?(%{job: %{commit: ^b, pid: pid}} when is_integer(pid), :sys.get_state(Check))
        end,
        "no standby of B"
      )

      %{job: %{pid: standby_b}} = :sys.get_state(Check)
      c = DeployWorld.remove(world, "SMOKE_WAITS")

      DeployWorld.eventually(
        fn -> DeployWorld.lock_line(world) == "green #{c}" end,
        "no lock at C"
      )

      refute Shell.alive?(standby_b)
      refute File.exists?(Path.join(world.home, "deploy-failed"))
      assert log(world) =~ ~r/\ADeploy of #{c} in green/
      refute log(world) =~ b

      # The Deploy files of guides/architecture/capacity.md: no old build log, and no file for the stopped Deploy.
      files = File.ls!(world.home) |> Enum.filter(&String.match?(&1, ~r/^(build|smoke|deploy)-/))
      assert Enum.sort(files) == ["build-green.log", "smoke-green"]
      assert_received {:stopped, 0}
    end
  end
end
