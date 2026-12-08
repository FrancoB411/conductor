defmodule Conductor.Start.BootTest do
  # conductor#215: the systemd user unit that starts Conductor at boot, priv/systemd/conductor.service. The test reads
  # the file: it runs `make start` in the run copy, as the TechLead does, and names no setting and no secret, because
  # make start reads them from ~/conductor/.env. test/conductor/start_test.exs tests the install of the unit.
  use ExUnit.Case, async: true

  alias Conductor.StartCommand

  @unit File.read!("priv/systemd/conductor.service")

  setup do
    {:ok, settings: StartCommand.unit_settings(@unit)}
  end

  test "the unit runs make start in the run copy, once at each boot", %{settings: settings} do
    assert settings["ExecStart"] == [
             "/usr/bin/env make --no-print-directory -C %h/conductor/blue start"
           ]

    assert settings["WantedBy"] == ["default.target"]
    assert settings["Type"] == ["oneshot"]
    assert settings["RemainAfterExit"] == ["yes"]
  end

  test "the unit finds Nix: systemd gives a unit no PATH of a login shell", %{settings: settings} do
    assert ["PATH=" <> path] =
             Enum.filter(settings["Environment"], &String.starts_with?(&1, "PATH="))

    assert path =~ "/nix/var/nix/profiles/default/bin"
  end

  test "a stop of the unit ends make start only, never a tmux session", %{settings: settings} do
    assert settings["KillMode"] == ["process"]
  end

  test "the unit names no secret and no setting", %{settings: settings} do
    code = Enum.map_join(settings, "\n", fn {key, values} -> Enum.join([key | values], " ") end)
    refute code =~ ~r/TOKEN|SECRET|PASSWORD|EnvironmentFile/i
  end
end
