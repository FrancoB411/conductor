defmodule Conductor.Core.Lifecycle.MovedIntoBuildTest do
  @moduledoc """
  The Check MovedIntoBuild (conductor#560; lib/conductor/core/lifecycle/checks/moved_into_build.ex): it passes on the
  Owner's approval, which `Conductor.Core.Approval` alone records, and reads no column. So no second part of Conductor
  decides that the Owner moved a Card out of Draft (guides/architecture/loop-and-state.md, section 1). Unit level: pure
  functions of Facts.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild

  @approved %Card{card: "c#1"}

  test "reads only the approval Fact" do
    assert MovedIntoBuild.facts() == [:approved]
  end

  test "passes on the approval, and fails without it, whatever the column" do
    for column <- [nil, "Draft", "Build", "Review", "Done"] do
      assert MovedIntoBuild.check(%{column: column, approved: @approved}) == :pass
      assert MovedIntoBuild.check(%{column: column}) == :fail
    end

    assert MovedIntoBuild.check(%{}) == :fail
  end

  test "has no fix, and only reads Facts" do
    assert MovedIntoBuild.fix() == nil
    refute MovedIntoBuild.outside_work?()
  end
end
