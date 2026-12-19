defmodule Conductor.Commands.NotifyEngineerTest do
  @moduledoc """
  NotifyEngineer types the notice of a new Input into a running Engineer's session, between its turns, through the
  AI Session Adapter (lib/conductor/commands/notify_engineer.ex, conductor#57).
  """

  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.NotifyEngineer
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Prompts
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @card "conductor#7"
  @notice %{card: @card, input: "new_comment", text: "Go."}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeAISession)

    # The StateKeeper keeps the state of each session for all the tests: the end of the Card's last session clears it.
    end_of_last = %SessionEnd{card: @card, exit_code: 0, started_at: 1, ended_at: 2, tokens: nil}
    :ok = StateKeeper.update(end_of_last)
  end

  defp hook(name),
    do: HookPass.send(@card, name, DateTime.utc_now(), %{})

  test "types the prompt of the Input into an Engineer that is between turns" do
    FakeAISession.start(@card, "The first prompt.")
    hook("Stop")

    assert NotifyEngineer.run(Scope.system(), @notice) == :ok

    assert NotifyEngineer.run(Scope.system(), %{
             card: @card,
             input: "card_changed",
             text: "Story, Out of Scope"
           }) == :ok

    assert NotifyEngineer.run(Scope.system(), %{@notice | input: "new_pull_request_comment"}) ==
             :ok

    assert FakeAISession.notices() == [
             {@card, Prompts.fill("engineer/new_comment", card: @card, comment: "Go.")},
             {@card,
              Prompts.fill("engineer/card_changed", card: @card, sections: "Story, Out of Scope")},
             {@card,
              Prompts.fill("engineer/new_pull_request_comment", card: @card, comment: "Go.")}
           ]
  end

  test "the notice of a stale Epic test names the Epic of the job and the two files of its Epic test (conductor#201)" do
    FakeAISession.start(@card, "The first prompt.")
    hook("Stop")
    stale = %{card: @card, input: "epic_test", text: @card, epic: "conductor#m3"}

    assert NotifyEngineer.run(Scope.system(), stale) == :ok
    assert [{@card, notice}] = FakeAISession.notices()
    assert notice =~ "conductor#m3"
    assert notice =~ "test/features/epic-conductor-m3.feature"
    assert notice =~ "test/features/epic_conductor_m3_test.exs"
    refute notice =~ "\n"

    # A job that names no Epic, such as one of an older form, gives no notice.
    assert NotifyEngineer.run(Scope.system(), %{stale | epic: nil}) == :ok
    assert NotifyEngineer.run(Scope.system(), Map.delete(stale, :epic)) == :ok
    assert length(FakeAISession.notices()) == 1
  end

  # guides/architecture/boundary.md, rule 4 (conductor#526): only a Sensor reads the OutsideWorld. The fake GitHost
  # holds the Card in the milestone of another Epic, so a read of the Card or the milestone would name it.
  test "the notice of a stale Epic test reads no Card and no milestone from the GitHost" do
    start_supervised!(Fake)
    Fake.add_card(@card)
    Fake.add_milestone("conductor", 4, "```gherkin\nFeature: F\n```\n", [@card])
    FakeAISession.start(@card, "The first prompt.")
    hook("Stop")

    stale = %{card: @card, input: "epic_test", text: @card, epic: "conductor#m3"}
    assert NotifyEngineer.run(Scope.system(), stale) == :ok
    assert [{@card, notice}] = FakeAISession.notices()
    refute notice =~ "conductor#m4"
    assert Fake.reads(:card) == 0
    assert Fake.reads(:milestone) == 0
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
    FakeAISession.start(@card, "The first prompt.")
    hook("Stop")

    assert NotifyEngineer.run(Scope.system(), %{@notice | input: "../first"}) ==
             {:error, {:unknown_input, "../first"}}

    assert FakeAISession.notices() == []
  end

  test "waits while the Engineer works on a turn, waits on a dialog, or has not ended its first turn" do
    FakeAISession.start(@card, "The first prompt.")
    assert NotifyEngineer.run(Scope.system(), @notice) == {:snooze, 30}

    for name <- ["UserPromptSubmit", "PostToolUse", "Notification", "PreToolUse"] do
      hook(name)
      assert NotifyEngineer.run(Scope.system(), @notice) == {:snooze, 30}
    end

    assert FakeAISession.notices() == []
  end

  test "types nothing with no Engineer running: the next start reads the newest Card" do
    assert NotifyEngineer.run(Scope.system(), @notice) == :ok
    assert FakeAISession.notices() == []
  end

  test "an Engineer's Scope may not notify an Engineer" do
    FakeAISession.start(@card, "The first prompt.")
    hook("Stop")
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert NotifyEngineer.run(engineer, @notice) == {:error, :unauthorized}
    assert FakeAISession.notices() == []
  end
end
