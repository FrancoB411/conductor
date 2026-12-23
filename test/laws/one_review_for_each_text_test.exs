defmodule Conductor.Laws.OneReviewForEachTextTest do
  @moduledoc """
  The law `OneReviewForEachText` (conductor#707): for any order of changes of a Card's text, comments, pushes, reads of
  the GitHost Sensor and ends of queued reviews, with no request of a person:

  - A review runs at most once for each commit and each Card text.
  - A changed text after a failed review of the newest commit gets its review.
  - The round of each review is the count of the reviewed commits, so only a push spends a fix try.

  The property drives the walk (`Conductor.Core.Lifecycle.walk/3`), the judge (`Conductor.Core.CodeReview.judge/5`) and
  the marker (`Conductor.Core.CodeReview.Comment`). It holds the jobs as ObanUniqueJob does: one job for each commit
  and each key of a request. The walk uses `Enum` and hashes, so Lynx does not translate it, and Lean checks no proof
  of this law: the property test is the law. The default `mix test` runs it.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CodeReview
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview, as: Review
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Lifecycle
  alias Conductor.LawCases
  alias Conductor.Test.CardText
  alias Conductor.Test.CoreGenerators

  @card CoreGenerators.card()

  # Three texts of one Card with the same checklist.
  @texts for n <- 1..3, do: CardText.valid(put: %{"Why It Matters" => "Reason #{n}."})

  @diff "diff --git a/a.ex b/a.ex\n--- a/a.ex\n+++ b/a.ex\n@@ -1 +1,2 @@\n a\n+b\n"
  @items [%{key: "DOD 1", text: "It works."}]
  @blocks "| DOD 1 | Fail | It works. | a.ex:2 | It does not. |"

  #   Rule: A review runs at most once for each commit and each Card text, unless a person asks for it
  #     Given any order of changes of the text, comments, pushes, reads and ends of reviews
  #     Then no commit has two reviews of one text, and only a push moves the round
  property "OneReviewForEachText: no commit gets two reviews of one text, and only a push spends a fix try" do
    check all(
            ready <- CoreGenerators.ready(),
            steps <- list_of(step(), max_length: 30),
            max_runs: LawCases.max_runs(2_000)
          ) do
      facts = ready |> Enum.reduce(%{}, &Facts.put(&2, &1)) |> Map.delete(:code_review)

      state = %{
        facts: facts,
        results: %{},
        text: hd(@texts),
        head: "commit-0",
        pushes: 0,
        edits: 0,
        queued: [],
        jobs: MapSet.new(),
        comments: []
      }

      # The last steps read the Card and end each review, until no review waits.
      state = Enum.reduce(steps, state, &act/2) |> settle()
      reviews = Comment.reviews(@card, state.comments)
      read = for review <- reviews, do: {review.commit, review.spec}

      assert read == Enum.uniq(read), "a text got two reviews of one commit: #{inspect(read)}"
      assert_rounds(reviews)
      assert_reviewed(state, reviews)
    end
  end

  defp step do
    frequency([
      {3, tuple({constant(:edit), member_of(@texts)})},
      {3, constant(:comment)},
      {1, constant(:push)},
      {4, constant(:read)},
      {3, constant(:end_review)}
    ])
  end

  defp act({:edit, text}, state), do: %{state | text: text, edits: state.edits + 1}
  # Gitea moves the time of the Card at each new comment too.
  defp act(:comment, state), do: %{state | edits: state.edits + 1}

  defp act(:push, %{pushes: pushes} = state),
    do: %{state | pushes: pushes + 1, head: "commit-#{pushes + 1}"}

  # The Sensor reads the Card, and the walk asks for a review: one job for each commit and each key of a request.
  defp act(:read, state) do
    facts = read(state)
    {walk, results} = Lifecycle.walk(@card, facts, state.results)
    state = %{state | facts: facts, results: results}
    key = {state.head, walk[:again]}

    if walk.fix == :review_code and walk.fingerprint != nil and key not in state.jobs do
      job = %{head: state.head, again: walk[:again], text: state.text}
      %{state | jobs: MapSet.put(state.jobs, key), queued: state.queued ++ [job]}
    else
      state
    end
  end

  defp act(:end_review, %{queued: []} = state), do: state

  # ReviewCode reviews no commit that a newer push replaced.
  defp act(:end_review, %{queued: [%{head: old} | rest], head: head} = state) when old != head,
    do: %{state | queued: rest}

  # Each review blocks on the same row, so each one can spend a fix try.
  defp act(:end_review, %{queued: [job | rest]} = state) do
    history = Comment.reviews(@card, state.comments)

    comment =
      @blocks
      |> CodeReview.judge(@items, %{commit: job.head, diff: @diff}, history)
      |> CodeReview.with_spec(job.text)
      |> Comment.text(job.head, "v1:x", job.again)

    act(:comment, %{state | queued: rest, comments: state.comments ++ [comment]})
  end

  defp settle(state) do
    state = act(:read, state)
    if state.queued == [], do: state, else: act(:end_review, state) |> settle()
  end

  # The Facts of the Card as the GitHost Sensor reads them now, with a green CI on its newest commit.
  defp read(%{facts: facts, head: head} = state) do
    time = DateTime.add(~U[2026-12-22 00:00:00Z], state.edits) |> DateTime.to_iso8601()

    facts =
      facts
      |> Facts.put(%Card{facts.card | body: state.text, updated_at: time})
      |> Facts.put(%PullRequest{facts.pull_request | head: head, ci_commit: head})
      |> Facts.put(%RequiredChecks{facts.required_checks | commit: head})

    case Comment.newest(@card, state.comments) do
      nil -> facts
      review -> Facts.put(facts, review)
    end
  end

  # Each round is the count of the commits that have a review so far, and the third one stops the Card.
  defp assert_rounds(reviews) do
    for {review, n} <- Enum.with_index(reviews, 1) do
      commits = reviews |> Enum.take(n) |> Enum.uniq_by(& &1.commit) |> length()
      assert review.round == commits
      assert review.verdict == if(commits > 2, do: "stop", else: "fail")
    end
  end

  # The newest commit has a review, and a review of it read the newest text, unless a `stop` waits for the Owner.
  defp assert_reviewed(state, reviews) do
    assert [_one | _more] =
             own = for(%{commit: commit} = r <- reviews, commit == state.head, do: r)

    unless List.last(own).verdict == "stop",
      do: assert(Review.spec_digest(state.text) in Enum.map(own, & &1.spec))
  end
end
