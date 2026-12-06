defmodule Conductor.Commands.WriteSettingsTest do
  # conductor#72: the Command write_settings has the AI Session Adapter write a session's settings with the lifted
  # rules, and only the system Scope and the Owner may run it.
  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.WriteSettings
  alias Conductor.Scope

  test "the system Scope writes the settings; an Engineer may not" do
    start_supervised!(Conductor.FakeAISession)
    params = %{account: "dendral-tech-lead", lifted: ["push_master"], locked: []}

    assert WriteSettings.run(Scope.system(), params) == :ok

    assert WriteSettings.run(Scope.for_engineer("conductor#1"), params) ==
             {:error, :unauthorized}

    assert Agent.get(Conductor.FakeAISession, & &1) == [
             {:write_settings, "dendral-tech-lead", ["push_master"], []}
           ]
  end

  # conductor#126: a job queued before the locked files came holds none, so the settings of an Engineer deny each
  # locked file of its repo, and the TechLead's deny none.
  test "a job with no locked files denies each locked file of an Engineer's repo, and none of the TechLead's" do
    start_supervised!(Conductor.FakeAISession)
    params = WriteSettings.__params__(%{"card" => "card-conductor-9", "lifted" => []})
    assert params == %{account: "card-conductor-9", lifted: []}

    assert WriteSettings.run(Scope.system(), params) == :ok
    assert WriteSettings.run(Scope.system(), %{account: "dendral-tech-lead", lifted: []}) == :ok

    assert Agent.get(Conductor.FakeAISession, &Enum.reverse/1) == [
             {:write_settings, "card-conductor-9", [],
              ["AGENTS.md", "PHOENIX.md", "engineering-guidelines.md"]},
             {:write_settings, "dendral-tech-lead", [], []}
           ]
  end
end
