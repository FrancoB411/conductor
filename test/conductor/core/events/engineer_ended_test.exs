defmodule Conductor.Core.Events.EngineerEndedTest do
  @moduledoc "The EngineerEnded Event of an update of the Engineers (lib/conductor/core/events/engineer_ended.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Events.EngineerEnded
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Work

  @at ~U[2026-12-05 15:00:00Z]

  describe "of/4 (conductor#202)" do
    test "an Engineer that ran and runs no more, while the work goes on, gives one EngineerEnded named by its last line" do
      assert EngineerEnded.of("c#1", {true, @at}, false, false) == [
               %EngineerEnded{card: "c#1", ended: "2026-12-05T15:00:00Z"}
             ]

      assert EngineerEnded.of("c#1", {true, nil}, false, false) == [
               %EngineerEnded{card: "c#1", ended: "no-line"}
             ]
    end

    test "an Engineer that runs, or that did not run, gives none" do
      for {was, now} <- [{true, true}, {false, true}, {false, false}] do
        assert EngineerEnded.of("c#1", {was, @at}, now, false) == []
      end
    end

    test "a Card whose work ended gives none: the Stop Command removes the label" do
      assert EngineerEnded.of("c#1", {true, @at}, false, true) == []
    end
  end

  describe "Work.over?/2" do
    test "the work ends in Done, off the Board or with its issue closed, and goes on in any other Stage" do
      assert Work.over?(%{column: "Done"}, %{stage: :done})
      assert Work.over?(%{column: nil}, %{stage: :build})

      assert Work.over?(%{column: "Build", card: %Card{card: "c#1", state: "closed"}}, %{
               stage: :build
             })

      refute Work.over?(%{column: "Build"}, %{stage: :build})
      refute Work.over?(%{column: "Review"}, nil)
    end
  end
end
