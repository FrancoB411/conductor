defmodule Conductor.Core.Events.EngineerEndedTest do
  @moduledoc "The EngineerEnded Event of an update of the Engineers (lib/conductor/core/events/engineer_ended.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Events.EngineerEnded
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Work

  @build %{column: "Build", card: %Card{card: "c#1", updated_at: "2026-12-05T15:00:00Z"}}

  describe "of/4 is a level, not a change (conductor#202, conductor#538)" do
    test "a Card in Build or Review whose work goes on, with no Engineer and no Command in flight, gives one EngineerEnded named by the newest change of its issue" do
      for column <- ["Build", "Review"] do
        facts = %{@build | column: column}

        assert EngineerEnded.of("c#1", {facts, %{stage: :build}}, false, false) ==
                 [%EngineerEnded{card: "c#1", ended: "2026-12-05T15:00:00Z"}]
      end

      assert EngineerEnded.of("c#1", {%{column: "Build"}, nil}, false, false) == [
               %EngineerEnded{card: "c#1", ended: "no-read"}
             ]
    end

    test "it takes no earlier mark of the Engineer: the same Facts give the same Event at each pass and after a restart" do
      first = EngineerEnded.of("c#1", {@build, %{stage: :build}}, false, false)
      assert first == EngineerEnded.of("c#1", {@build, %{stage: :build}}, false, false)
      assert [_event] = first
    end

    test "a running Engineer, or a Command in flight such as a restart of the Engineer, gives none" do
      for {running?, acting?} <- [{true, false}, {false, true}, {true, true}] do
        assert EngineerEnded.of("c#1", {@build, %{stage: :build}}, running?, acting?) == []
      end
    end

    test "a Card out of Build and Review, or whose work ended, gives none: the Stop Command removes the label" do
      for facts <- [
            %{@build | column: "Draft"},
            %{@build | column: "Done"},
            %{@build | column: nil},
            %{@build | card: %Card{card: "c#1", state: "closed"}}
          ] do
        assert EngineerEnded.of("c#1", {facts, %{stage: :build}}, false, false) == []
      end

      assert EngineerEnded.of("c#1", {@build, %{stage: :done}}, false, false) == []
      assert EngineerEnded.of("c#1", {nil, nil}, false, false) == []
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
