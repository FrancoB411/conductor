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
end
