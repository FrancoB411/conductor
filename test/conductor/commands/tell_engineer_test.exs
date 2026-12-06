defmodule Conductor.Commands.TellEngineerTest do
  @moduledoc "TellEngineer tells a running Engineer that CI ended red, through the Engineer Adapter (lib/conductor/commands/tell_engineer.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.TellEngineer
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeEngineer)
    :ok
  end

  test "tells the running Engineer of the Card about the red commit" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert TellEngineer.run(Scope.system(), %{card: "conductor#7", commit: "c0ffee1"}) == :ok
    assert FakeEngineer.prompts() == [{"conductor#7", "c0ffee1"}]
    assert FakeEngineer.fresh_starts() == []
  end

  test "names each failed check of the red commit with the address of its log (conductor#274)" do
    Fake.add_card("conductor#7")
    Fake.open_pull_request("conductor#7", "c0ffee1")
    Fake.ci_failed("conductor#7")
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert TellEngineer.run(Scope.system(), %{card: "conductor#7", commit: "c0ffee1"}) == :ok
    assert [{:tell, "conductor#7", prompt}] = Enum.drop(FakeEngineer.calls(), 1)
    assert prompt =~ "The failed checks: `test` (log: http://git.test/actions/runs/1/jobs/1)."
  end

  test "fails with no Engineer running on the Card, so ObanUniqueJob tries it again" do
    assert TellEngineer.run(Scope.system(), %{card: "conductor#7", commit: "c0ffee1"}) ==
             {:error, :not_running}

    assert FakeEngineer.prompts() == []
  end

  test "an Engineer's Scope may not tell an Engineer" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert TellEngineer.run(engineer, %{card: "conductor#7", commit: "c0ffee1"}) ==
             {:error, :unauthorized}

    assert FakeEngineer.prompts() == []
  end
end
