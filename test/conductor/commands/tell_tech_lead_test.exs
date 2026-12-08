defmodule Conductor.Commands.TellTechLeadTest do
  @moduledoc """
  TellTechLead types the TechLead's to-do list into the TechLead's session, between its turns, through the AI Session
  Adapter (lib/conductor/commands/tell_tech_lead.ex, conductor#275). The Card test covers the typing between turns;
  this test covers a session in a turn, a session that does not run, and a Role that may not tell the TechLead.
  """

  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.TellTechLead
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Scope

  @list %{
    card: "tech-lead",
    fingerprint: "v1:" <> String.duplicate("a", 64),
    count: 1,
    text: "NEW conductor#1 CI failed (ci-failed), 10 min left",
    at: "2026-12-05 3:00 PM EST"
  }

  setup tags do
    # The StateKeeper saves the state of each session that a hook changes (conductor#121).
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeAISession)
    :ok
  end

  defp hook(name),
    do: HookPass.send(:tech_lead, name, DateTime.utc_now(), %{})

  test "Exceptions: with no TechLead session, it types nothing and fails, so Oban tries again" do
    assert TellTechLead.run(Scope.system(), @list) == {:error, :no_tech_lead_session}
    assert FakeAISession.notices() == []
  end

  test "Interfaces: during a turn of the TechLead, it waits and asks again" do
    FakeAISession.start(:tech_lead, "The first prompt.")
    hook("UserPromptSubmit")
    assert TellTechLead.run(Scope.system(), @list) == {:snooze, 30}
    assert FakeAISession.notices() == []

    hook("Stop")
    assert TellTechLead.run(Scope.system(), @list) == :ok
    assert [{:tech_lead, text}] = FakeAISession.notices()
    assert text =~ @list.fingerprint
    assert text =~ "\n2026-12-05 3:00 PM EST\n\n1 item.\n"
  end

  test "Exceptions: a Role that may not tell the TechLead types nothing" do
    FakeAISession.start(:tech_lead, "The first prompt.")
    hook("Stop")
    engineer = %Scope{Scope.system() | role: :engineer}
    assert TellTechLead.run(engineer, @list) == {:error, :unauthorized}
    assert FakeAISession.notices() == []
  end
end
