defmodule Conductor.Features.Conductor215Test do
  # dendral/conductor#215: Conductor starts by itself when the workstation boots. Each `make start` installs and
  # enables the systemd user unit conductor.service (priv/systemd/conductor.service), and the unit runs `make start` in
  # the run copy at each boot; lingering lets it start with no login. A step runs the real `make start` and the Mix
  # task's logic in a temporary home, with the stand-ins of test/support/start_command.ex and a stand-in systemctl, so
  # no test changes the systemd of the machine. The real reboot is the smoke test: the TechLead records it on the Card.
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

  defwhen ~r/^the workstation boots\z/, _, %{start: start, started: started} do
    # systemd starts each enabled unit of default.target: the start enabled conductor.service there.
    assert ["daemon-reload"] in started.systemctl
    assert ["enable", "conductor.service"] in started.systemctl
    unit = File.read!(Path.join(start.home, ".config/systemd/user/conductor.service"))
    {:ok, %{unit: unit, settings: StartCommand.unit_settings(unit)}}
  end

  defthen ~r/^Conductor runs within 5 minutes, holds the Lock and reads the Board\z/,
          _,
          %{unit: unit, settings: settings} do
    # The installed unit is the file of the run copy, enabled at boot: test/conductor/start/boot_test.exs checks that it
    # runs make start in the run copy and names no secret. make start takes the Lock and starts the Poller, which reads
    # the Board (test/features/conductor_31_test.exs). The real reboot is the smoke test that the TechLead records.
    assert unit == File.read!("priv/systemd/conductor.service")
    assert settings["WantedBy"] == ["default.target"]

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
