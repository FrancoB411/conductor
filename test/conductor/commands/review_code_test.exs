defmodule Conductor.Commands.ReviewCodeTest do
  @moduledoc """
  ReviewCode calls the Reviewer once for each commit, and writes one review comment (dendral/conductor#165;
  lib/conductor/commands/review_code.ex). Integration level: the Command runs through ObanUniqueJob on the real
  database, with the test GitHost, the test Reviewer and the StateKeeper.
  """

  # Not async: the test GitHost, the test Reviewer and the StateKeeper are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.ReviewCode
  alias Conductor.Core.Facts.Column
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # The Card text of the job: the text that the GitHost Sensor read, which the Checks passed (conductor#526).
  @text CardText.valid(
          put: %{"Enforced Rules" => "- A rule of the read text: `test/a_test.exs`."}
        )

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    start_supervised!(FakeReviewer)
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    Fake.move(card, "Review")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    {:ok, card: card}
  end

  test "the same fingerprint calls the Reviewer once, however many times the Command is picked or run",
       %{
         card: card
       } do
    command = %{
      command: :review_code,
      card: card,
      fingerprint: "c0ffee1",
      head: "c0ffee1",
      card_text: @text
    }

    assert ObanUniqueJob.enqueue(command, "A test enqueues it.") == :ok
    assert ObanUniqueJob.enqueue(command, "A test enqueues it.") == :dropped
    assert %{success: 1} = Oban.drain_queue(queue: :default)

    # A second run of the Command, such as a retry after a restart, finds the saved result and reviews nothing.
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok

    assert length(FakeReviewer.calls(card)) == 1
    assert {:ok, [comment]} = Fake.comments(card)
    assert comment =~ "<!-- code-review commit=c0ffee1 "

    # The GitHost Sensor reads the review: the walk passes the review, and the CommandPicker picks no second one.
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    assert %{fix: :merge_pull_request} = StateKeeperReads.walk(card)
  end

  test "a new commit gets its own review, which reads the reviews before it", %{card: card} do
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    Fake.push(card, "c0ffee2")
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee2"}) == :ok

    assert length(FakeReviewer.calls(card)) == 2
    assert {:ok, [_first, second]} = Fake.comments(card)
    assert second =~ "commit=c0ffee2 "
    assert second =~ "round=2 "
  end

  test "a pull request with a newer commit is not reviewed at the older one", %{card: card} do
    Fake.push(card, "c0ffee2")
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    assert FakeReviewer.calls(card) == []
    assert Fake.comments(card) == {:ok, []}
  end

  test "the Reviewer reads the Card spec, the checklist and the diff in its one prompt", %{
    card: card
  } do
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    assert [{prompt, ask}] = FakeReviewer.calls(card)
    assert prompt =~ "## The checklist"
    assert prompt =~ "## The diff"
    assert ask =~ "#{card} at commit c0ffee1"
  end

  test "a guide that the GitHost cannot read stops the review, and the Command gives the error",
       %{card: card} do
    Fake.fail_files(:not_found)

    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) ==
             {:error, :not_found}

    assert FakeReviewer.calls(card) == []
    assert Fake.comments(card) == {:ok, []}
  end

  test "the checklist holds a RULE row for each section with a checked by review line, of dendral/guides and then of the Card's repo, at master (conductor#300)",
       %{card: card} do
    Fake.put_archive("guides", "master", [
      {"testing.md", "## Scenarios\n\nRun them.\n(checked by review: one)\n"},
      {"notes.txt", "## Not a Guide\n(checked by review: no)\n"}
    ])

    Fake.put_archive("conductor", "master", [
      {"guides/architecture/simple.md", "## Simple\n\n(checked by review: two)\n"},
      {"README.md", "## Not Under guides\n(checked by review: no)\n"}
    ])

    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    assert [{prompt, _ask}] = FakeReviewer.calls(card)
    assert prompt =~ "RULE testing.md#scenarios:\n## Scenarios\n\nRun them."
    assert prompt =~ "RULE guides/architecture/simple.md#simple:"
    refute prompt =~ "not-a-guide"
    refute prompt =~ "not-under-guides"

    [universal, own] =
      for key <- ["RULE testing.md#scenarios", "RULE guides/architecture/simple.md#simple"],
          do: :binary.match(prompt, key)

    assert universal < own
  end

  test "an Engineer's Scope may not run the code review", %{card: card} do
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert ReviewCode.run(engineer, %{card: card, card_text: @text, head: "c0ffee1"}) ==
             {:error, :unauthorized}

    assert FakeReviewer.calls(card) == []
  end

  # guides/architecture/boundary.md, rule 4 (conductor#526): only a Sensor reads the OutsideWorld. The fake GitHost
  # holds a newer Card text, so a read of the Card would change the spec of the review.
  test "reviews against the Card text of the job, and reads no Card from the GitHost", %{
    card: card
  } do
    Fake.write_card(card, CardText.valid(put: %{"Enforced Rules" => "- A newer rule."}))

    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    assert [{prompt, _ask}] = FakeReviewer.calls(card)
    assert prompt =~ "A rule of the read text"
    refute prompt =~ "A newer rule."
    assert Fake.reads(:card) == 0
    assert Fake.reads(:milestone) == 0
  end
end
