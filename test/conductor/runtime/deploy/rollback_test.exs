defmodule Conductor.Runtime.Deploy.RollBackTest do
  @moduledoc """
  The watch time of RollBack (conductor#211): a new copy that runs past it is good, so its later exit starts no
  RollBack; and a new copy checks master first after the watch time, so no Deploy changes the folder that the old copy
  still runs from.
  Each test runs on a Deploy home in a temporary folder (test/support/deploy_world.ex).
  """

  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Lock

  @moduletag :tmp_dir

  test "a new copy that runs past the watch time and exits later starts no RollBack", %{
    tmp_dir: tmp
  } do
    world = DeployWorld.home(tmp)
    test = self()
    DeployWorld.configure(world, "green", watch_secs: 1)
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
    b = DeployWorld.commit(world, "b.txt")

    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "blue #{b}" end,
      "Blue holds no lock at B"
    )

    # The watch time passes with Blue at work: Green exits.
    assert_receive {:stopped, 0}, 10_000
    assert DeployWorld.lock_status() == :released

    # Blue exits later: Green takes no lock, and records no failure.
    Shell.stop(DeployWorld.copy_pid(world.home, "blue"))
    :ok = Lock.take()

    assert DeployWorld.lock_status() == :released
    refute DeployWorld.held?(world)
    assert DeployWorld.lock_line(world) == "blue #{b}"
    refute File.exists?(Path.join(world.home, "deploy-failed"))
    refute_received {:stopped, _code}
  end

  test "a copy that a Deploy started checks master first after the watch time", %{tmp_dir: tmp} do
    world = DeployWorld.home(tmp)

    # Blue, which a Deploy started at A: the old copy watches it from the free folder for 60 s.
    DeployWorld.configure(world, "blue", standby: world.a, watch_secs: 60)
    assert first_check() == 60_000

    # A copy that `make start` started has no old copy that watches it: it checks master at once.
    DeployWorld.configure(world, "blue", standby: nil, watch_secs: 60)
    assert first_check() == 0
  end

  # The delay of the first run of the Poller of the check of Deploy, in the child spec of a copy.
  defp first_check do
    %{start: {Supervisor, :start_link, [children, _opts]}} =
      Deploy.Supervisor.child_spec(work: [], stop: fn _code -> :ok end)

    {Lock, %{work: work}} = Enum.find(children, &match?({Lock, _}, &1))

    %{start: {Periodic, :start_link, [opts]}} =
      Enum.find(work, &match?(%{id: :conductor_deploy_check}, &1))

    Keyword.fetch!(opts, :initial_delay)
  end
end
