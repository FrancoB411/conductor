defmodule Conductor.Features.Conductor57Test do
  # dendral/conductor#57: the Engineer of a Card in Build always works from the latest Card state. When the TechLead or
  # the Owner comments on the Card or its pull request, or changes the Card text, Conductor types one short notice
  # into the Engineer's session, and waits until the Engineer is between turns. A changed Check result or CI result
  # reaches the Engineer once, by the prompt of a red CI or the Fresh Start of a failed review.
  # Each step runs the board reconcile on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex), then runs the Commands it picked. The keys that the Claude Code Engineer types are
  # unit tests (test/conductor/adapters/ai_session/claude_code_test.exs).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-57.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Test.CardText

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # A Card in Build whose Engineer runs and has an open pull request, as the Owner's drag and the reconcile leave it.
  # The Engineer works on a turn: its last hook is the prompt it got.
  defgiven ~r/^a Card in Build\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    turn(card, "UserPromptSubmit")
    reconcile()
    assert FakeAISession.starts() == [card]
    :ok
  end

  # Scenario: A new comment of the TechLead reaches the Engineer

  defwhen ~r/^the TechLead posts a comment on the Card or its pull request\z/, _, %{card: card} do
    Fake.post_comment(card, "Cover the empty list too.\n\nThanks. <!-- from=tech-lead -->", :card)
    Fake.post_comment(card, "Rename `go/1` to `run/1`.", :pull_request)
    reconcile()

    # The Engineer is on a turn: Conductor types nothing into it yet.
    assert FakeAISession.notices() == []

    # The turn ends; the notices wait no longer.
    turn(card, "Stop")
    run_waiting_commands()
    reconcile()
    :ok
  end

  defthen ~r/^the Engineer acts on the comment with no person passing it on\z/, _, %{card: card} do
    assert [{^card, on_card}, {^card, on_pull_request}] = FakeAISession.notices()

    assert on_card =~ "New comment on #{card}: Cover the empty list too. Thanks."
    assert on_card =~ "Act on it."
    refute on_card =~ "from=tech-lead"

    assert on_pull_request =~
             "New comment on the pull request of #{card}: Rename `go/1` to `run/1`."

    # One notice for each comment: the reconcile after the delivery sends nothing again.
    reconcile()
    run_waiting_commands()
    assert length(FakeAISession.notices()) == 2
    :ok
  end

  # Scenario: A change to the Card text in Build reaches the Engineer

  defwhen ~r/^the Owner changes the text of the Card\z/, _, %{card: card} do
    turn(card, "Stop")
    Fake.write_card(card, CardText.valid(put: %{"Out of Scope" => "- The Board page."}))
    reconcile()
    :ok
  end

  defthen ~r/^the Engineer works from the new text with no person passing it on\z/, _, %{
    card: card
  } do
    assert [{^card, notice}] = FakeAISession.notices()
    assert notice =~ "Card #{card} changed: Out of Scope. Read the Card again"

    # The same text again sends nothing.
    reconcile()
    assert length(FakeAISession.notices()) == 1
    :ok
  end

  # Scenario: A changed Check result or CI result reaches the Engineer once

  defwhen ~r/^a Check result or the CI result changes, and then the same result shows again\z/,
          _,
          %{card: card} do
    # The Engineer ends its turn, so the Fresh Start of the failed review types at once (conductor#274).
    turn(card, "Stop")

    # The CI result: CI fails on the newest commit, and the same red result shows on the next reconciles.
    Fake.ci_failed(card)
    reconcile()
    reconcile()

    # A Check result: CI passes on a new commit, and Conductor's code review fails it (ReviewNotFailed records Fail).
    # The same Fail shows on the next reconciles.
    Fake.push(card, "commit-2")
    Fake.ci_passed(card)

    Fake.add_comment(
      card,
      MarkerSignature.sign(
        card,
        "<!-- code-review commit=commit-2 inputs=v1:x round=1 blocking=DOD 2 verdict=fail -->"
      )
    )

    reconcile()
    reconcile()
    :ok
  end

  defthen ~r/^the Engineer receives the change once, and receives nothing for the repeat\z/,
          _,
          %{card: card} do
    assert FakeAISession.prompts() == [{card, "commit-1"}]
    assert FakeAISession.fresh_starts() == [card]

    # Conductor's own comment is no Input: the review reached the Engineer by its Fresh Start only.
    assert FakeAISession.notices() == []
    :ok
  end

  # The Engineer's hook `hook` writes its state line, as Claude Code's hooks do (conductor#53).
  defp turn(card, hook),
    do: HookPass.send(card, hook, DateTime.utc_now(), %{})

  # Runs each Command that waits for a later time, such as a notice that waited for the end of a turn.
  defp run_waiting_commands, do: Oban.drain_queue(queue: :default, with_scheduled: true)
end
