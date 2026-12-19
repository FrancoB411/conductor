defmodule Conductor.Commands.TellEngineerTest do
  @moduledoc "TellEngineer tells a running Engineer that CI ended red, through the AI Session Adapter (lib/conductor/commands/tell_engineer.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.TellEngineer
  alias Conductor.FakeAISession
  alias Conductor.Scope

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    :ok
  end

  test "tells the running Engineer of the Card about the red commit" do
    FakeAISession.start("conductor#7", "The first prompt.")

    assert TellEngineer.run(Scope.system(), %{card: "conductor#7", commit: "c0ffee1"}) == :ok
    assert FakeAISession.prompts() == [{"conductor#7", "c0ffee1"}]
    assert FakeAISession.fresh_starts() == []
  end

  # guides/architecture/boundary.md, rule 4 (conductor#526): only a Sensor reads the OutsideWorld. The fake GitHost
  # holds a red pull request, and the prompt names the tool ci_log in place of the failed checks.
  test "names the tool ci_log, and reads no status, no Card and no milestone from the GitHost (conductor#274)" do
    Fake.add_card("conductor#7")
    Fake.open_pull_request("conductor#7", "c0ffee1")
    Fake.ci_failed("conductor#7")
    FakeAISession.start("conductor#7", "The first prompt.")

    assert TellEngineer.run(Scope.system(), %{card: "conductor#7", commit: "c0ffee1"}) == :ok
    assert [{:tell, "conductor#7", prompt}] = Enum.drop(FakeAISession.calls(), 1)
    assert prompt =~ "CI ended red on commit c0ffee1"
    assert prompt =~ "call the tool ci_log with conductor#7"
    refute prompt =~ "The failed checks"
    refute function_exported?(Fake, :failed_checks, 2)
    assert Fake.reads(:card) == 0
    assert Fake.reads(:milestone) == 0
  end

  test "fails with no Engineer running on the Card, so ObanUniqueJob tries it again" do
    assert TellEngineer.run(Scope.system(), %{card: "conductor#7", commit: "c0ffee1"}) ==
             {:error, :not_running}

    assert FakeAISession.prompts() == []
  end

  test "an Engineer's Scope may not tell an Engineer" do
    FakeAISession.start("conductor#7", "The first prompt.")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert TellEngineer.run(engineer, %{card: "conductor#7", commit: "c0ffee1"}) ==
             {:error, :unauthorized}

    assert FakeAISession.prompts() == []
  end
end
