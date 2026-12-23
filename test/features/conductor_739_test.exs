defmodule Conductor.Features.Conductor739Test do
  # dendral/conductor#739: `conductor stop` ends both copies of Conductor. The first two scenarios run the real command
  # (scripts/conductor) on two stand-in copies (test/support/copies.ex). The crash runs the real Lock of the old copy,
  # Green, in this VM, as the tests of conductor#211 do.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the crash changes the Deploy config, and starts the named Lock.
  use Cabbage.Feature, async: false, file: "conductor-739.feature"

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Test.Copies

  @moduletag :tmp_dir

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: The Owner stops Conductor right after a Deploy

  defgiven ~r/^the new copy took the Lock 2 minutes ago, and the old copy watches it\z/,
           _,
           %{tmp_dir: tmp} do
    copies = Copies.home(tmp)
    Copies.start(copies, "green", "old-commit", "watch")
    Copies.start(copies, "blue", "new-commit", "hold")
    {:ok, %{copies: copies}}
  end

  defwhen ~r/^the Owner types "conductor stop"\z/, _, %{copies: copies} do
    {out, code} = Copies.stop(copies)
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^no copy of Conductor runs\z/, _, %{copies: copies, out: out, code: code} do
    assert code == 0, out
    assert out =~ "conductor: Conductor stopped."
    assert Copies.running(copies.home) == []
    assert Copies.lock_free?(copies.home)
  end

  defthen ~r/^the file deploy-failed names no commit\z/, _, %{copies: copies} do
    refute File.exists?(Copies.failed(copies.home))
  end

  # Scenario: The Owner stops Conductor on a quiet day

  defgiven ~r/^one copy holds the Lock and no other copy runs\z/, _, %{tmp_dir: tmp} do
    copies = Copies.home(tmp)
    Copies.start(copies, "blue", "new-commit", "hold")

    # The tmux server holds every session. Its command line names the release of Blue: it is the command that made the
    # session conductor (Conductor.Start), and the server keeps it.
    server = ~w(new-session -d -s conductor _build/prod/rel/conductor/bin/conductor start)
    args = ["-c", "read -r _", "tmux" | server]
    pid = Copies.process(System.find_executable("bash"), args, Path.join(copies.home, "blue"))
    {:ok, %{copies: copies, sessions: pid}}
  end

  defthen ~r/^the sessions of the TechLead and the Engineers keep running\z/,
          _,
          %{sessions: pid} do
    assert Shell.alive?(pid)
  end

  # Scenario: A new copy crashes after a Deploy

  defgiven ~r/^the new copy holds the Lock and the old copy watches it\z/, _, %{tmp_dir: tmp} do
    test = self()
    world = DeployWorld.home(tmp)
    DeployWorld.configure(world, "green", watch_secs: 60)
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Green has no Lock")
    b = DeployWorld.commit(world, "b.txt")

    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "blue #{b}" end,
      "Blue has no Lock at B"
    )

    assert DeployWorld.lock_status() == :watching
    {:ok, %{world: world}}
  end

  defwhen ~r/^the new copy crashes with no stop command\z/, _, %{world: world} do
    Shell.stop(DeployWorld.copy_pid(world.home, "blue"))
    :ok
  end

  defthen ~r/^the old copy takes the Lock back, as today\z/, _, %{world: world} do
    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{world.a}" end,
      "Green has no Lock at A"
    )

    assert DeployWorld.lock_status() == :holding
    assert DeployWorld.held?(world)
    refute_received {:stopped, _code}
  end
end
