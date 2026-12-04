defmodule Conductor.Commands.TellEngineerTest do
  @moduledoc "TellEngineer tells a running Engineer that CI ended red, through the Engineer Adapter (lib/conductor/commands/tell_engineer.ex)."

  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.TellEngineer
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(FakeEngineer)
    :ok
  end

  test "tells the running Engineer of the Card about the red commit" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert TellEngineer.run(Scope.system(), %{card: "conductor#7", commit: "c0ffee1"}) == :ok
    assert FakeEngineer.prompts() == [{"conductor#7", "c0ffee1"}]
    assert FakeEngineer.fresh_starts() == []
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
