defmodule Conductor.Commands.WriteSettingsTest do
  # conductor#72: the Command write_settings has the Engineer Adapter write a session's settings with the lifted
  # rules, and only the system Scope and the Owner may run it.
  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.WriteSettings
  alias Conductor.Scope

  test "the system Scope writes the settings; an Engineer may not" do
    start_supervised!(Conductor.FakeEngineer)
    params = %{account: "dendral-tech-lead", lifted: ["push_master"]}

    assert WriteSettings.run(Scope.system(), params) == :ok

    assert WriteSettings.run(Scope.for_engineer("conductor#1"), params) ==
             {:error, :unauthorized}

    assert Agent.get(Conductor.FakeEngineer, & &1) == [
             {:write_settings, "dendral-tech-lead", ["push_master"]}
           ]
  end
end
