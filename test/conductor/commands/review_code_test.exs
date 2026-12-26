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
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.Commands.ReviewCode
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # The Card text of the job: the text that the GitHost Sensor read, which the Checks passed (conductor#526).
  @text CardText.valid(
          put: %{"Enforced Rules" => "- A rule of the read text: `test/a_test.exs`."}
        )

  # A diff that changes one file of the pull request.
  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # A verified Fail of DOD 1 of CardText.valid/1: its quote is the DOD 1 line, and it names a new line of @diff.
  @fail """
  | Row | Result | Quote | Where | Reason |
  | --- | --- | --- | --- | --- |
  | DOD 1 | Fail | Given a Card, when it builds, then its test passes. | lib/report.ex:2 | It has no test. |
  | SCORE | 5 | | | The test is missing. |
  """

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
    :ok = GitHostSensor.read(card)
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    assert %{fix: :merge_pull_request} = StateKeeperReads.walk(card)
  end

  test "a new commit gets its own review, which reads the reviews before it", %{card: card} do
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    Fake.push(card, "c0ffee2")
    Fake.set_diff(card, @diff)
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee2"}) == :ok

    assert length(FakeReviewer.calls(card)) == 2
    assert {:ok, [_first, second]} = Fake.comments(card)
    assert second =~ "commit=c0ffee2 "
    assert second =~ "round=2 "
  end

  test "a changed Card text gets one more review of the commit, and a person's request always gets one (conductor#707)",
       %{card: card} do
    changed = @text <> "\nThe TechLead answered.\n"
    digest = CodeReview.spec_digest(changed)
    job = %{card: card, card_text: @text, head: "c0ffee1"}
    amended = %{job | card_text: changed} |> Map.put(:again, digest)

    assert ReviewCode.run(Scope.system(), job) == :ok
    assert ReviewCode.run(Scope.system(), amended) == :ok
    assert ReviewCode.run(Scope.system(), amended) == :ok
    assert length(FakeReviewer.calls(card)) == 2

    # The job names a text that the first review read: no other review.
    first = Map.put(job, :again, CodeReview.spec_digest(@text))
    assert ReviewCode.run(Scope.system(), first) == :ok
    assert length(FakeReviewer.calls(card)) == 2

    # A person's request names its time, and gives one new review of the same text and the same round.
    asked = Map.put(amended, :again, "1797832800")
    assert ReviewCode.run(Scope.system(), asked) == :ok
    assert ReviewCode.run(Scope.system(), asked) == :ok
    assert length(FakeReviewer.calls(card)) == 3
    assert {:ok, [_first, _amended, last]} = Fake.comments(card)
    assert last =~ "round=1 "
    assert last =~ "again=1797832800"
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

  # The Enforced Rule of conductor#590: "A newest commit with the inputs of a passed review gets that pass again, with
  # no call to the Reviewer." An update of the branch from master gives a new commit with the same diff.
  test "a newest commit with the inputs of a passed review gets that pass again, with no call to the Reviewer",
       %{card: card} do
    Fake.set_diff(card, @diff)
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    Fake.push(card, "c0ffee2")
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee2"}) == :ok

    assert [{_prompt, ask}] = FakeReviewer.calls(card)
    assert ask =~ "at commit c0ffee1"
    assert {:ok, [pass, carried]} = Fake.comments(card)
    assert carried =~ "Pass, carried from commit c0ffee1."
    refute carried =~ "| SCORE |"

    # The carried pass holds the fingerprint and the round of the pass, so the GitHost Sensor reads a pass of c0ffee2.
    [_all, inputs, spec] = Regex.run(~r/inputs=(\S+) spec=(\S+)/, pass)

    assert carried =~
             "<!-- code-review commit=c0ffee2 inputs=#{inputs} spec=#{spec} round=1 blocking= verdict=pass -->"

    :ok = GitHostSensor.read(card)

    assert %{commit: "c0ffee2", verdict: "pass", inputs: ^inputs} =
             StateKeeperReads.facts(card).code_review
  end

  # The Enforced Rule of conductor#651: "A review runs only when it can change the verdict." After a pass the blocking
  # set is empty, and a later round can only shrink it, so master's RULE text and line numbers cannot change it.
  test "a pass carries over a branch update that changes only master's RULE text and line numbers",
       %{card: card} do
    Fake.put_archive("conductor", "master", [
      {"guides/rules.md", "## Short Lines\n\nKeep each line short.\n(checked by review: one)\n"}
    ])

    Fake.set_diff(card, @diff)
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok

    Fake.put_archive("conductor", "master", [
      {"guides/rules.md",
       "## Short Lines\n\nKeep each line under 120 characters.\n(checked by review: one)\n"}
    ])

    Fake.push(card, "c0ffee2")

    Fake.set_diff(
      card,
      String.replace(
        @diff,
        "@@ -1,2 +1,3 @@",
        "index 3333333..4444444 100644\n@@ -7,2 +7,3 @@ defmodule Report do"
      )
    )

    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee2"}) == :ok

    assert [{_prompt, ask}] = FakeReviewer.calls(card)
    assert ask =~ "at commit c0ffee1"
    assert {:ok, [pass, carried]} = Fake.comments(card)
    assert carried =~ "Pass, carried from commit c0ffee1."

    # The carried pass keeps the digest of the Card text of the pass.
    [_all, spec] = Regex.run(~r/spec=(\S+)/, pass)
    assert carried =~ "spec=#{spec} round=1"
  end

  test "a change of the pull request's own change after a pass gets its own review", %{card: card} do
    Fake.set_diff(card, @diff)
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    Fake.push(card, "c0ffee2")
    Fake.set_diff(card, String.replace(@diff, "[card]", "[card, :tests]"))
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee2"}) == :ok
    assert length(FakeReviewer.calls(card)) == 2
  end

  test "a request to run the Check again reviews a commit with the inputs of a pass", %{
    card: card
  } do
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    Fake.push(card, "c0ffee2")

    assert ReviewCode.run(Scope.system(), %{
             card: card,
             card_text: @text,
             head: "c0ffee2",
             again: "2026-12-19T12:00:00Z"
           }) == :ok

    assert length(FakeReviewer.calls(card)) == 2
  end

  # conductor#696: a Deploy stopped the job after its comment, and the new copy runs it again.
  test "a request that a review answered already writes no second review", %{card: card} do
    job = %{card: card, card_text: @text, head: "c0ffee1", again: "2026-12-19T12:00:00Z"}
    assert ReviewCode.run(Scope.system(), job) == :ok
    assert ReviewCode.run(Scope.system(), job) == :ok
    assert length(FakeReviewer.calls(card)) == 1
  end

  test "a changed Card spec gets its own review", %{card: card} do
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    Fake.push(card, "c0ffee2")
    text = CardText.valid(put: %{"Enforced Rules" => "- Another rule: `test/b_test.exs`."})
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: text, head: "c0ffee2"}) == :ok

    assert length(FakeReviewer.calls(card)) == 2
  end

  test "a failed review never carries: a commit with its inputs gets a call to the Reviewer", %{
    card: card
  } do
    Fake.set_diff(card, @diff)
    FakeReviewer.answer(card, @fail)
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    Fake.push(card, "c0ffee2")
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee2"}) == :ok
    assert length(FakeReviewer.calls(card)) == 2
    assert {:ok, [failed, second]} = Fake.comments(card)
    assert failed =~ "verdict=fail"
    refute second =~ "carried"
  end

  # A marker that Conductor wrote before conductor#590 holds a fingerprint of the commit, the prompt and the model.
  test "a pass with an old marker gets one call to the Reviewer for the newest commit", %{
    card: card
  } do
    Fake.add_comment(
      card,
      MarkerSignature.sign(
        card,
        "<!-- code-review commit=c0ffee0 inputs=v1:0ld0ld round=1 blocking= verdict=pass -->"
      )
    )

    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok
    assert ReviewCode.run(Scope.system(), %{card: card, card_text: @text, head: "c0ffee1"}) == :ok

    assert [{_prompt, ask}] = FakeReviewer.calls(card)
    assert ask =~ "at commit c0ffee1"
  end
end
