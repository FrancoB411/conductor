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
             {:write_settings, :tech_lead, ["push_master"], []}
           ]
  end

  # conductor#327: the job names the Engineer's Card as the Board names it, so the settings are of that Card, also for
  # a repo with capitals.
  test "an Engineer's job writes the settings of the Card that the job names" do
    start_supervised!(Conductor.FakeAISession)

    params =
      WriteSettings.__params__(%{
        "card" => "card-dendral-platform-716",
        "lifted" => [],
        "locked" => ["AGENTS.md"],
        "engineer" => "Dendral-Platform#716"
      })

    assert WriteSettings.run(Scope.system(), params) == :ok

    assert Agent.get(Conductor.FakeAISession, & &1) == [
             {:write_settings, "Dendral-Platform#716", [], ["AGENTS.md"]}
           ]
  end

  # conductor#327: a job queued before the Card came names no Card, so for an Engineer it writes nothing, and the next
  # start of the session hands the write again. The TechLead's settings deny no locked file.
  test "a job with no Card writes nothing for an Engineer, and the TechLead's settings with no locked file" do
    start_supervised!(Conductor.FakeAISession)

    params =
      WriteSettings.__params__(%{"card" => "card-conductor-9", "lifted" => [], "locked" => []})

    assert params == %{account: "card-conductor-9", lifted: []}

    assert WriteSettings.run(Scope.system(), params) == :ok
    assert WriteSettings.run(Scope.system(), %{account: "dendral-tech-lead", lifted: []}) == :ok

    assert Agent.get(Conductor.FakeAISession, & &1) == [{:write_settings, :tech_lead, [], []}]
  end
end
