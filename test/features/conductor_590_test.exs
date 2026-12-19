defmodule Conductor.Features.Conductor590Test do
  # dendral/conductor#590: a passed code review holds across an update of the branch from master. ReviewCode writes the
  # pass again for the new commit when the diff, the Card text and the RULE rows are those of the pass, and calls no
  # Reviewer. A push that changes the diff, or a RULE row that master changes, gets a review of its own. It drives the
  # real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as the tests of
  # conductor#473 and conductor#548 do.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-590.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A Card whose text passes SpecValid (conductor#199).
  @text CardText.valid(
          story: """
          Feature: The Owner reads the report
            Scenario: The report names the Card
              Given a Card
              When the report runs
              Then the report holds it
          """,
          put: %{
            "Success Criteria" => "- The report names the Card in its first line. Test: unit"
          }
        )

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # The diff after the Engineer's push: one more changed line.
  @pushed_diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,4 @@
   defmodule Report do
  +  def lines(card), do: [card]
  +  def title(card), do: card
   end
  """

  # A guide of the Card's repo at master with one RULE row (conductor#300).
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

  # Background of each scenario

  defgiven ~r/^a Card whose review passed at commit A\z/, _, _ do
    card = passed_card()
    {:ok, %{card: card, a: "c0ffee1"}}
  end

  # Scenario: Conductor updates a passed branch from master

  defgiven ~r/^Conductor updates the branch from master to commit B, and master changed no file of the pull request\z/,
           _,
           %{card: card} do
    {:ok, %{b: update_from_master(card)}}
  end

  defwhen ~r/^the walk stops at CodeReviewPassed for B\z/, _, %{card: card, b: b} do
    Twin.ci(card, "success")
    tick(card)
    assert %{head: ^b} = Twin.pull_request(card)
    :ok
  end

  defthen ~r/^ReviewCode writes a pass of B that names A, and the Reviewer gets no call\z/,
          _,
          %{card: card, a: a, b: b} do
    assert [_pass, carried] = reviews(card)
    assert carried =~ "Conductor's code review of commit #{b}: Pass, carried from commit #{a}."
    assert carried =~ "<!-- code-review commit=#{b} "
    assert carried =~ "verdict=pass"
    refute carried =~ "| SCORE |"

    # The Reviewer got only the call of the review of A.
    assert [{_prompt, ask}] = FakeReviewer.calls(card)
    assert ask =~ "at commit #{a}"

    # The carried pass passes CodeReviewPassed for B, so the Card merges.
    tick(card)
    assert StateKeeperReads.results(card)[CodeReviewPassed].result == :pass
    assert %{merged: true} = Twin.pull_request(card)
    :ok
  end

  # Scenario: The Engineer pushes a change after a pass

  defwhen ~r/^the Engineer pushes commit B, which changes a file of the pull request\z/,
          _,
          %{card: card} do
    Twin.push(card, "c0ffee2", @pushed_diff)
    Twin.merge_master(card, "c0ffee2")
    Twin.ci(card, "success")
    ticks(card, 3)
    {:ok, %{b: "c0ffee2"}}
  end

  # Scenario: A guide rule changes on master

  defwhen ~r/^master changes the text of a RULE row, and Conductor updates the branch to commit B\z/,
          _,
          %{card: card} do
    [repo, _number] = String.split(card, "#")
    Twin.commit_file(repo, @rule_guide, @changed_rule)
    b = update_from_master(card)
    Twin.ci(card, "success")
    ticks(card, 3)
    {:ok, %{b: b}}
  end

  defthen ~r/^ReviewCode calls the Reviewer once for B\z/, _, %{card: card, b: b} do
    assert [{_prompt_a, _ask_a}, {_prompt_b, ask_b}] = FakeReviewer.calls(card)
    assert ask_b =~ "at commit #{b}"

    assert [_pass, second] = reviews(card)
    assert second =~ "<!-- code-review commit=#{b} "
    refute second =~ "carried"
    :ok
  end

  # A reversible Card whose pull request at c0ffee1 passed CI and whose code review passed there. Its merge comes at
  # the next pass.
  defp passed_card do
    repo = "carried-#{System.unique_integer([:positive])}"
    Twin.commit_file(repo, @rule_guide, @rule)
    card = Twin.add_card(repo)
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    tick_until_review(card, 5)

    assert [review] = reviews(card)
    assert review =~ "commit=c0ffee1 "
    assert review =~ "verdict=pass"
    assert [{prompt, _ask}] = FakeReviewer.calls(card)
    assert prompt =~ "Keep each line short."
    assert %{merged: false, head: "c0ffee1"} = Twin.pull_request(card)
    card
  end

  # At the pass that merges the Card, another Card merges to master first, so Gitea refuses the merge
  # (conductor#308). The merge queue updates the branch from master in the same pass: the new head, B.
  defp update_from_master(card) do
    Twin.race_merge(card)
    tick(card)
    assert %{head: "update-" <> _ = b} = Twin.pull_request(card)
    b
  end

  defp tick_until_review(card, tries) do
    tick(card)
    if reviews(card) == [] and tries > 1, do: tick_until_review(card, tries - 1)
  end

  defp reviews(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One Poller pass for one Card: each Sensor reads it, the board reconcile gives the Board order of the Build column,
  # and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    {:ok, column} = Gitea.column(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%BuildOrder{order: [card]})
    Oban.drain_queue(queue: :default)
  end
end
