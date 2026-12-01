defmodule Conductor.Commands.StepBackTest do
  @moduledoc "StepBack makes a running Engineer step back through the Engineer Adapter (lib/conductor/commands/step_back.ex)."

  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.StepBack
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(FakeEngineer)
    :ok
  end

  test "makes the running Engineer of the Card step back" do
    FakeEngineer.start("conductor#7")

    assert StepBack.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeEngineer.step_backs() == ["conductor#7"]
    assert FakeEngineer.starts() == ["conductor#7"]
  end

  test "fails with no Engineer running on the Card, so ObanUniqueJob tries it again" do
    assert StepBack.run(Scope.system(), %{card: "conductor#7"}) == {:error, :not_running}
    assert FakeEngineer.step_backs() == []
  end

  test "an Engineer's Scope may not make an Engineer step back" do
    FakeEngineer.start("conductor#7")
    engineer = Scope.for_account("engineer-1", :engineer)

    assert StepBack.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeEngineer.step_backs() == []
  end
end
