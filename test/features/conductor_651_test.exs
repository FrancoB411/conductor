defmodule Conductor.Features.Conductor651Test do
  # dendral/conductor#651: a code review verdict stands for the Card's text and the pull request's own change. A pass
  # carries over an update of the branch from master, even when master changed RULE text and the line numbers of the
  # pull request's files. A change of the Card after a failed review runs the review again on the same commit, keyed
  # with the time of the change, with no push. A change of the Card after a pass runs no review. It drives the real
  # Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#473
  # and conductor#590 do.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-651.feature"

  import Conductor.Inputs.ReviewTicks

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @story """
  Feature: The Owner reads the report
    Scenario: The report names the Card
      Given a Card
      When the report runs
      Then the report holds it
  """

  @criteria "- The report names the Card in its first line. Test: unit\n- The report lists each test of the Card. Test: unit"

  @audit "- **Reuse:** None: the plan adds no new module, table, Command, Check, Cause or Stage.\n- **Gaps:** None."

  # A Card whose text passes SpecValid (conductor#199), with the Definition of Done line that a review fails.
  @text CardText.valid(
          story: @story,
          put: %{"Success Criteria" => @criteria, "Audit" => @audit}
        )

  # The same Card after the TechLead clears the Definition of Done line that no code could meet.
  @amended CardText.valid(
             story: @story,
             put: %{
               "Success Criteria" => "- The report names the Card in its first line. Test: unit",
               "Audit" => @audit
             }
           )

  # The same Card after the TechLead changes a Gaps line: no row of the checklist changes.
  @gaps_changed CardText.valid(
                  story: @story,
                  put: %{
                    "Success Criteria" => @criteria,
                    "Audit" =>
                      "- **Reuse:** None: the plan adds no new module, table, Command, Check, Cause or Stage.\n- **Gaps:** The report reads no Epic."
                  }
                )

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  index 1111111..2222222 100644
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@ defmodule Report do
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # The same change of the pull request after master added lines above it: new blob ids and new line numbers.
  @shifted_diff """
  diff --git a/lib/report.ex b/lib/report.ex
  index 3333333..4444444 100644
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -7,2 +7,3 @@ defmodule Report do
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # A verified Fail on DOD 2: its quote is the DOD 2 line, and it names a new line of the diff.
  @fail_dod_2 """
  | Row | Result | Quote | Where | Reason |
  | --- | --- | --- | --- | --- |
  | DOD 1 | Pass | | | |
  | DOD 2 | Fail | The report lists each test of the Card. | lib/report.ex:2 | It lists the Card only. |
  | SCORE | 6 | | | The list of tests is missing. |
  """

  # A guide of the Card's repo at master with one RULE row (conductor#300), and master's later text of it.
  @rule_guide "guides/rules.md"
  @rule "## Short Lines\n\nKeep each line short.\n(checked by review: a length needs judgment)\n"
  @changed_rule "## Short Lines\n\nKeep each line under 120 characters.\n(checked by review: a length needs judgment)\n"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: A pass carries over a branch update

  defgiven ~r/^a passed review of a Card's pull request\z/, _, _ do
    card = reviewed_card("carry")
    assert [review] = reviews(card)
    assert review =~ "commit=c0ffee1 "
    assert review =~ "verdict=pass"
    {:ok, %{card: card}}
  end

  defgiven ~r/^Conductor updates the branch from master, and master changed RULE text and line numbers of the pull request's files\z/,
           _,
           %{card: card} do
    [repo, _number] = String.split(card, "#")
    Twin.commit_file(repo, @rule_guide, @changed_rule)
    Twin.race_merge(card)
    tick(card)
    assert %{head: "update-" <> _ = b} = Twin.pull_request(card)
    Twin.diff(card, @shifted_diff)
    {:ok, %{b: b}}
  end

  defwhen ~r/^the Card's text is the same as at the review\z/, _, %{card: card, b: b} do
    assert StateKeeper.card(card).body == @text
    Twin.ci(card, "success")
    tick(card)
    assert %{head: ^b} = Twin.pull_request(card)
    :ok
  end

  defthen ~r/^ReviewCode writes a carried pass and calls no Reviewer\z/, _, %{card: card, b: b} do
    assert [_pass, carried] = reviews(card)
    assert carried =~ "Conductor's code review of commit #{b}: Pass, carried from commit c0ffee1."
    assert carried =~ "verdict=pass"

    # The Reviewer got only the call of the review of c0ffee1.
    assert [{_prompt, ask}] = FakeReviewer.calls(card)
    assert ask =~ "at commit c0ffee1"

    tick(card)
    assert StateKeeperReads.results(card)[CodeReviewPassed].result == :pass
    :ok
  end

  # Scenario: A change of the Card reruns a failed review

  defgiven ~r/^a failed review of the newest commit of a Card\z/, _, _ do
    card = reviewed_card("rerun", answer: @fail_dod_2)
    assert [review] = reviews(card)
    assert review =~ "commit=c0ffee1 "
    assert review =~ "round=1 blocking=DOD 2 verdict=fail"
    assert StateKeeperReads.stage(card) == :build
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead changes the Card's Definition of Done\z/, _, %{card: card} do
    Twin.write_card(card, @amended)
    ticks(card, 3)
    :ok
  end

  defthen ~r/^the code review runs again on that commit, keyed with the time of the change, with no push\z/,
          _,
          %{card: card} do
    assert %{head: "c0ffee1"} = Twin.pull_request(card)
    assert length(FakeReviewer.calls(card)) == 2

    # The rerun names the time of the change: the newest edit of the Card, in Unix seconds.
    {:ok, edited, 0} = DateTime.from_iso8601(StateKeeper.card(card).updated_at)
    at = Integer.to_string(DateTime.to_unix(edited))
    assert [_failed, again] = reviews(card)
    assert again =~ "commit=c0ffee1 "
    assert again =~ "verdict=pass again=#{at} -->"

    # The rerun answered the change: a later tick reviews nothing again.
    ticks(card, 2)
    assert length(FakeReviewer.calls(card)) == 2
  end

  # Scenario: A change of the Card does not rerun a passed review

  # An Irreversible Card waits in Review for the Owner after its pass, so its pass stays on its newest commit.
  defgiven ~r/^a passed review of the newest commit of a Card\z/, _, _ do
    card = reviewed_card("passed", label: "change/irreversible")
    assert [review] = reviews(card)
    assert review =~ "commit=c0ffee1 "
    assert review =~ "verdict=pass"
    assert %{merged: false, head: "c0ffee1"} = Twin.pull_request(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead changes a Gaps line of the Card\z/, _, %{card: card} do
    Twin.write_card(card, @gaps_changed)
    ticks(card, 3)
    assert StateKeeper.card(card).body == @gaps_changed
    :ok
  end

  defthen ~r/^no new review runs\z/, _, %{card: card} do
    assert [_pass] = reviews(card)
    assert [_call] = FakeReviewer.calls(card)
    :ok
  end

  # Beyond the scenarios: the Rule this Card keeps. A review runs only when it can change the verdict, so a change of
  # the Card's checklist after a pass runs no review either: a later round can only shrink the blocking set.
  test "A change of the Definition of Done after a pass runs no review" do
    card = reviewed_card("passed-dod", label: "change/irreversible")
    Twin.write_card(card, @amended)
    ticks(card, 3)
    assert [_pass] = reviews(card)
    assert [_call] = FakeReviewer.calls(card)
  end

  # A Card in Build whose pull request at c0ffee1 passed CI, and whose code review gave `answer` (a pass when nil).
  defp reviewed_card(name, opts \\ []) do
    repo = "#{name}-#{System.unique_integer([:positive])}"
    Twin.commit_file(repo, @rule_guide, @rule)
    card = Twin.add_card(repo)
    Twin.write_card(card, @text)
    if label = opts[:label], do: Twin.label(card, label)
    Twin.move(card, "Build")
    tick(card)
    # The Engineer ends its turn, so a Fresh Start types at once (conductor#274).
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    if answer = opts[:answer], do: FakeReviewer.answer(card, answer)
    tick_until_review(card, 5)
    # The walk reads the failed review and moves the Card back to Build.
    if opts[:answer], do: tick(card)
    card
  end
end
