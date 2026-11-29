defmodule Conductor.Core.CommandPickerTest do
  @moduledoc "The CommandPicker picks Commands from the Event alone (lib/conductor/core/command_picker.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged

  test "an Event that names the merge as its fix gives one merge Command" do
    event = %CardChanged{
      card: "c#1",
      stage: :review,
      fix: :merge_pull_request,
      fingerprint: "abc"
    }

    assert CommandPicker.pick(event) == [
             %{command: :merge_pull_request, card: "c#1", fingerprint: "abc"}
           ]

    assert CommandPicker.pick(event) == CommandPicker.pick(event)
  end

  test "an Event with no fix, or with no fingerprint, gives no Command" do
    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :build}) == []

    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :review, fix: :merge_pull_request}) ==
             []
  end

  test "an Event whose fix starts the Engineer gives one start Command, with the Card's fingerprint" do
    event = %CardChanged{
      card: "c#1",
      stage: :build,
      fix: :start_engineer,
      fingerprint: "c#1:start_engineer",
      column: "Build"
    }

    assert CommandPicker.pick(event) == [
             %{command: :start_engineer, card: "c#1", fingerprint: "c#1:start_engineer"}
           ]
  end

  test "a Stage later than the Card's column gives a move to the column of the Stage, never a move back" do
    review = %CardChanged{card: "c#1", stage: :review, column: "Build"}

    assert CommandPicker.pick(review) == [
             %{command: :move_card, card: "c#1", fingerprint: "c#1:review"}
           ]

    done = %CardChanged{card: "c#1", stage: :done, column: "Review"}

    assert CommandPicker.pick(done) == [
             %{command: :move_card, card: "c#1", fingerprint: "c#1:done"}
           ]

    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :review, column: "Review"}) == []
    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :build, column: "Review"}) == []
    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :done, column: "Backlog"}) == []
  end

  test "a green pull request in Build gives the merge and the move to Review" do
    event = %CardChanged{
      card: "c#1",
      stage: :review,
      fix: :merge_pull_request,
      fingerprint: "abc",
      column: "Build"
    }

    assert [%{command: :merge_pull_request}, %{command: :move_card}] = CommandPicker.pick(event)
  end

  test "the move's fingerprint names the column it moves the Card into" do
    assert CommandPicker.move_column("conductor#20:review") == "Review"
    assert CommandPicker.move_column("conductor#20:done") == "Done"
  end
end
