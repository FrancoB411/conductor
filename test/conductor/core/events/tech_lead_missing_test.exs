defmodule Conductor.Core.Events.TechLeadMissingTest do
  # conductor#291: the StateKeeper gives one TechLeadMissing Event for each absence of the TechLead's session.
  use ExUnit.Case, async: true

  alias Conductor.Core.Events.TechLeadMissing

  test "a session that goes missing gives one Event, named by the time of the Clock" do
    assert TechLeadMissing.of(:running, :missing, 100) ==
             {:missing, [%TechLeadMissing{since: "100"}]}

    assert TechLeadMissing.of(nil, :missing, 100) == {:missing, [%TechLeadMissing{since: "100"}]}
  end

  test "a session that stays missing gives no second Event" do
    assert TechLeadMissing.of(:missing, :missing, 200) == {:missing, []}
  end

  test "before the first Clock Fact the mark stays, so the next Fact gives the Event" do
    assert TechLeadMissing.of(nil, :missing, nil) == {nil, []}
    assert TechLeadMissing.of(:running, :missing, nil) == {:running, []}
  end

  test "a running session, or a Sensor that did not look, gives no Event" do
    assert TechLeadMissing.of(:missing, :running, 300) == {:running, []}
    assert TechLeadMissing.of(:running, nil, 300) == {nil, []}
  end
end
