defmodule Conductor.Commands.NotifyEngineerTest do
  @moduledoc """
  NotifyEngineer types the notice of a new Input into a running Engineer's session, between its turns, through the
  Engineer Adapter (lib/conductor/commands/notify_engineer.ex, conductor#57).
  """

  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.NotifyEngineer
  alias Conductor.FakeEngineer
  alias Conductor.Prompts
  alias Conductor.Scope

  @card "conductor#7"
  @notice %{card: @card, input: "new_comment", text: "Go."}

  setup do
    start_supervised!(FakeEngineer)
    :ok
  end

  defp hook(name),
    do: FakeEngineer.write_line(@card, FakeEngineer.state_line(name, DateTime.utc_now(), %{}))

  test "types the prompt of the Input into an Engineer that is between turns" do
    FakeEngineer.start(@card, "The first prompt.")
    hook("Stop")

    assert NotifyEngineer.run(Scope.system(), @notice) == :ok

    assert NotifyEngineer.run(Scope.system(), %{
             card: @card,
             input: "card_changed",
             text: "Story, Out of Scope"
           }) == :ok

    assert NotifyEngineer.run(Scope.system(), %{@notice | input: "new_pull_request_comment"}) ==
             :ok

    assert FakeEngineer.notices() == [
             {@card, Prompts.fill("engineer/new_comment", card: @card, comment: "Go.")},
             {@card,
              Prompts.fill("engineer/card_changed", card: @card, sections: "Story, Out of Scope")},
             {@card,
              Prompts.fill("engineer/new_pull_request_comment", card: @card, comment: "Go.")}
           ]
  end

  test "the prompts name the Card and the Input, on one line, from Conductor" do
    changed = Prompts.fill("engineer/card_changed", card: @card, sections: "Story")
    assert changed =~ "Card conductor#7 changed: Story. Read the Card again"

    comment = Prompts.fill("engineer/new_pull_request_comment", card: @card, comment: "Go.")
    assert comment =~ "New comment on the pull request of conductor#7: Go. Act on it."

    for text <- [changed, comment] do
      refute text =~ "\n"
      assert text =~ "<!-- from=conductor -->"
    end
  end

  test "an Input of no known kind types nothing" do
    FakeEngineer.start(@card, "The first prompt.")
    hook("Stop")

    assert NotifyEngineer.run(Scope.system(), %{@notice | input: "../first"}) ==
             {:error, {:unknown_input, "../first"}}

    assert FakeEngineer.notices() == []
  end

  test "waits while the Engineer works on a turn, waits on a dialog, or has not ended its first turn" do
    FakeEngineer.start(@card, "The first prompt.")
    assert NotifyEngineer.run(Scope.system(), @notice) == {:snooze, 30}

    for name <- ["UserPromptSubmit", "PostToolUse", "Notification", "PreToolUse"] do
      hook(name)
      assert NotifyEngineer.run(Scope.system(), @notice) == {:snooze, 30}
    end

    assert FakeEngineer.notices() == []
  end

  test "types nothing with no Engineer running: the next start reads the newest Card" do
    assert NotifyEngineer.run(Scope.system(), @notice) == :ok
    assert FakeEngineer.notices() == []
  end

  test "an Engineer's Scope may not notify an Engineer" do
    FakeEngineer.start(@card, "The first prompt.")
    hook("Stop")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert NotifyEngineer.run(engineer, @notice) == {:error, :unauthorized}
    assert FakeEngineer.notices() == []
  end
end
