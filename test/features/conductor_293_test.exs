defmodule Conductor.Features.Conductor293Test do
  # dendral/conductor#293: the boot start of conductor#215 names its root step, and the developer can turn it off.
  # `make start` reads the lingering of the user; when it is off, it prints `sudo loginctl enable-linger <user>`.
  # `make boot-off` writes the marker ~/conductor/boot-off and removes the unit, and `make start` keeps it off;
  # `make boot-on` deletes the marker and installs the unit again. Each step runs the logic of the Mix tasks
  # (Conductor.Start.run/1, Conductor.Start.Boot.off/2 and on/2) in a temporary home, with the stand-ins of
  # test/support/start_command.ex, so no test changes the systemd or the lingering of the machine.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-293.feature"

  alias Conductor.Start.Boot
  alias Conductor.StartCommand

  @moduletag :tmp_dir

  @unit ".config/systemd/user/conductor.service"

  # Scenario: make start names the root step when lingering is off

  defgiven ~r/^the user's lingering is off\z/, _, %{tmp_dir: tmp} do
    start = StartCommand.home(tmp)
    StartCommand.env_file(start, ["GITEA_TOKEN=read-293", "GITEA_REVIEWER_TOKEN=merge-293"])
    {:ok, %{start: start, linger: "no"}}
  end

  defwhen ~r/^the developer runs make start\z/, _, %{start: start} = state do
    %{code: 0, started: %{result: :ok} = started} =
      StartCommand.make_start(start, [{"USER", "ada"}], File.cwd!(),
        linger: Map.get(state, :linger, "yes")
      )

    {:ok, %{started: started}}
  end

  defthen ~r/^it prints the step sudo loginctl enable-linger with the user's name, and no secret\z/,
          _,
          %{started: started} do
    assert ["show-user", "ada", "--property=Linger", "--value"] in started.loginctl
    assert Enum.any?(started.said, &(&1 =~ "sudo loginctl enable-linger ada"))
    refute Enum.any?(started.said, &(&1 =~ ~r/read-293|merge-293/))
  end

  # Scenario: The boot start stays off (and: The boot start comes back on)

  defgiven ~r/^the developer ran make boot-off\z/, _, %{tmp_dir: tmp} do
    start = StartCommand.home(tmp)
    StartCommand.env_file(start, ["GITEA_TOKEN=read-293"])
    # A start before the boot-off installed the unit, as each make start of conductor#215 does.
    %{code: 0} = StartCommand.make_start(start, [{"USER", "ada"}])
    assert File.exists?(Path.join(start.home, @unit))

    said = Boot.off(%{"HOME" => start.home}, StartCommand.boot_tools())
    assert Enum.any?(said, &(&1 =~ "make boot-on"))
    {:ok, %{start: start}}
  end

  defthen ~r/^the unit is not installed, and make start says the boot start is off\z/,
          _,
          %{start: start, started: started} do
    refute File.exists?(Path.join(start.home, @unit))
    refute ["enable", "conductor.service"] in started.systemctl

    assert Enum.any?(
             started.said,
             &(&1 =~ "start: Conductor does not start at boot: the boot start is off")
           )
  end

  defwhen ~r/^the developer runs make boot-on\z/, _, %{start: start} do
    test = self()
    tools = StartCommand.boot_tools("yes", &send(test, {:boot_on, &1}))
    said = Boot.on(%{"HOME" => start.home, "USER" => "ada"}, tools)
    {:ok, %{said: said}}
  end

  defthen ~r/^the unit is installed and enabled again\z/, _, %{start: start, said: said} do
    assert_received {:boot_on, {:systemctl, ["enable", "conductor.service"]}}

    assert File.read!(Path.join(start.home, @unit)) ==
             File.read!("priv/systemd/conductor.service")

    refute File.exists?(Path.join(start.home, "conductor/boot-off"))
    assert Enum.any?(said, &(&1 =~ "starts at boot"))

    # And the next make start keeps it on.
    %{started: started} = StartCommand.make_start(start, [{"USER", "ada"}])
    assert ["enable", "conductor.service"] in started.systemctl
  end
end
