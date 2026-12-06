defmodule Conductor.Commands.FreshStartTest do
  @moduledoc "FreshStart gives a running Engineer a Fresh Start through the Engineer Adapter (lib/conductor/commands/fresh_start.ex)."

  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.FreshStart
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(FakeEngineer)
    # The first prompt reads the Card's Epic (conductor#201): this Card names none.
    start_supervised!(Conductor.Adapters.GitHost.Fake)
    Conductor.Adapters.GitHost.Fake.add_card("conductor#7")
    :ok
  end

  test "gives the running Engineer of the Card a Fresh Start" do
    FakeEngineer.start("conductor#7", "The first prompt.")

    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert FakeEngineer.fresh_starts() == ["conductor#7"]
    assert FakeEngineer.starts() == ["conductor#7"]
  end

  test "fails with no Engineer running on the Card, so ObanUniqueJob tries it again" do
    assert FreshStart.run(Scope.system(), %{card: "conductor#7"}) == {:error, :not_running}
    assert FakeEngineer.fresh_starts() == []
  end

  test "an Engineer's Scope may not give an Engineer a Fresh Start" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert FreshStart.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert FakeEngineer.fresh_starts() == []
  end
end
