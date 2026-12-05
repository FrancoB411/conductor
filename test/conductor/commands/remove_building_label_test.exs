defmodule Conductor.Commands.RemoveBuildingLabelTest do
  @moduledoc "RemoveBuildingLabel removes the Building label of a Card with no running Engineer (lib/conductor/commands/remove_building_label.ex)."

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.RemoveBuildingLabel
  alias Conductor.FakeEngineer
  alias Conductor.Scope

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeEngineer)
    Fake.add_card("conductor#7")
    Fake.add_label("conductor#7", "Building")
    Fake.add_label("conductor#7", "status:backlog")
    :ok
  end

  test "removes only the Building label, and a second run changes nothing more" do
    assert RemoveBuildingLabel.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert Fake.labels("conductor#7") == ["status:backlog"]
    assert RemoveBuildingLabel.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert Fake.labels("conductor#7") == ["status:backlog"]
  end

  test "keeps the label when an Engineer runs on the Card again" do
    FakeEngineer.start("conductor#7", "The first prompt.")
    assert RemoveBuildingLabel.run(Scope.system(), %{card: "conductor#7"}) == :ok
    assert "Building" in Fake.labels("conductor#7")
  end

  test "an Engineer's Scope may not remove the label" do
    engineer = %Scope{account: "engineer-1", role: :engineer}
    assert RemoveBuildingLabel.run(engineer, %{card: "conductor#7"}) == {:error, :unauthorized}
    assert "Building" in Fake.labels("conductor#7")
  end
end
