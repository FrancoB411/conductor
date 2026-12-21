defmodule Conductor.Features.Conductor215Test do
  # dendral/conductor#215: Conductor starts by itself when the workstation boots. Since conductor#622, the one-time
  # setup installs and enables the system unit conductor (priv/systemd/conductor.service), and the unit runs
  # scripts/start.sh of the run copy at each boot. A step runs the real scripts/start.sh and the Mix task's logic in a
  # temporary home, with the stand-ins of test/support/start_command.ex, so no test changes the systemd of the machine.
  # test/features/conductor_622_test.exs runs the unit itself through a stand-in systemctl. The real reboot is the
  # smoke test: the TechLead records it on the Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-215.feature"

  alias Conductor.DeployWorld
  alias Conductor.StartCommand

  @moduletag :tmp_dir

  # Scenario: The machine restarts

  defgiven ~r/^Conductor ran before the restart\z/, _, %{tmp_dir: tmp} do
    ctx = StartCommand.home(tmp)
    StartCommand.env_file(ctx, ["GITEA_TOKEN=read-215", "GITEA_REVIEWER_TOKEN=merge-215"])
    %{code: 0, started: %{result: :ok} = started} = StartCommand.make_start(ctx)
    {:ok, %{start: ctx, started: started}}
  end

  defwhen ~r/^the workstation boots\z/, _, %{started: started} do
    # systemd starts each enabled unit of multi-user.target: the one-time setup enabled the unit conductor there.
    assert started.result == :ok
    unit = File.read!("priv/systemd/conductor.service")
    {:ok, %{unit: unit, settings: StartCommand.unit_settings(unit)}}
  end

  defthen ~r/^Conductor runs within 5 minutes, holds the Lock and reads the Board\z/,
          _,
          %{unit: unit, settings: settings} do
    # The unit runs scripts/start.sh of the run copy, and names no secret. The start takes the Lock and starts the
    # Poller, which reads the Board (test/features/conductor_31_test.exs). The real reboot is the smoke test that the
    # TechLead records.
    assert Enum.all?(settings["ExecStart"], &(&1 =~ "/conductor/blue/scripts/start.sh"))
    refute unit =~ ~r/TOKEN|SECRET/
    assert settings["WantedBy"] == ["multi-user.target"]

    # A boot before the Git host answers fails; systemd tries again each 30 s, so Conductor runs within 5 minutes of
    # the Git host.
    assert settings["Restart"] == ["on-failure"]
    assert settings["RestartSec"] == ["30"]
  end

  # Scenario: A person runs make start after the boot start

  defgiven ~r/^Conductor started at boot\z/, _, %{tmp_dir: tmp} do
    start = StartCommand.home(tmp)
    world = %{home: Path.join(start.home, "conductor")}
    DeployWorld.configure(world, nil)
    # The lock lasts while this test process lives, as a copy that a boot started holds it.
    _holder = DeployWorld.hold_lock(world, "blue", start.master)
    {:ok, %{start: start, world: world}}
  end

  defwhen ~r/^the TechLead runs make start\z/, _, %{start: start} do
    StartCommand.env_file(start, ["GITEA_TOKEN=read-215"])
    {out, code} = StartCommand.run(start)
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^make start names the running copy and starts nothing\z/,
          _,
          %{start: start, world: world, out: out, code: code} do
    assert code == 0, out
    assert out =~ "start: blue works at commit #{String.slice(start.master, 0, 7)}"
    assert out =~ "make start starts no second copy"
    refute File.exists?(start.tmux_log)
    refute File.exists?(start.mix_log)
    assert DeployWorld.held?(world)
  end
end
