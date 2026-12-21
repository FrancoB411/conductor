defmodule Conductor.Core.Lifecycle.ReviewAgainTest do
  @moduledoc """
  A code review verdict stands for the Card's text and the pull request's own change (conductor#651): the carry key
  leaves out blob ids and line numbers (`CodeReview.own_change/1`), the marker records the digest of the Card text, and
  a change of that text after a failed review of the newest commit is a request to run `CodeReviewPassed` again
  (`ReviewAgain.again/2`). Unit level: pure functions.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CodeReview
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview, as: Review
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.ReviewAgain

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

  @text "### Now We Can\nThe report names the Card.\n"
  @amended "### Now We Can\nThe report names the Card and its tests.\n"
  @edited "2026-12-21T06:00:00Z"
  @edited_unix "1797832800"

  describe "the pull request's own change" do
    test "new blob ids and new line numbers give the same own change" do
      shifted =
        @diff
        |> String.replace("1111111..2222222", "3333333..4444444")
        |> String.replace("@@ -1,2 +1,3 @@ defmodule Report do", "@@ -7,2 +7,3 @@ def other do")

      assert CodeReview.own_change(shifted) == CodeReview.own_change(@diff)
      refute CodeReview.own_change(@diff) =~ "index "
    end

    test "a changed line gives a new own change" do
      changed = String.replace(@diff, "[card]", "[card, :tests]")
      refute CodeReview.own_change(changed) == CodeReview.own_change(@diff)
    end

    test "an empty diff gives an empty own change" do
      assert CodeReview.own_change("") == ""
    end
  end

  describe "the marker" do
    test "records the digest of the Card text, and reads it back" do
      result = %{
        rows: [],
        score: {"8", "Fine."},
        round: 1,
        blocking: [],
        verdict: "pass",
        spec: Review.spec_digest(@text)
      }

      text = Comment.text(result, "c0ffee1", "v1:x")
      digest = Review.spec_digest(@text)
      assert [%Review{spec: ^digest, inputs: "v1:x"}] = Comment.reviews("c#1", [text])
    end

    test "a marker written before conductor#651 has no digest" do
      old = "<!-- code-review commit=c0 inputs=v1:x round=1 blocking=DOD 1 verdict=fail -->"
      assert [%Review{spec: nil, inputs: "v1:x", verdict: "fail"}] = Comment.reviews("c#1", [old])
    end
  end

  describe "a change of the Card's text" do
    test "after a failed review of the newest commit asks to run the review again, at the time of the change" do
      facts = facts("fail", @amended)
      assert ReviewAgain.again(CodeReviewPassed, facts) == @edited_unix
      assert ReviewAgain.stop(ReviewNotFailed, facts) == {CodeReviewPassed, @edited_unix}
    end

    test "after a pass asks for nothing" do
      assert ReviewAgain.again(CodeReviewPassed, facts("pass", @amended)) == nil
    end

    test "after a stop asks for nothing: the fix tries are spent, and the Card waits for the Owner" do
      assert ReviewAgain.again(CodeReviewPassed, facts("stop", @amended)) == nil
    end

    test "the same text asks for nothing, so the review that answers the change ends it" do
      assert ReviewAgain.again(CodeReviewPassed, facts("fail", @text)) == nil
    end

    test "a failed review of an older commit asks for nothing: the newest commit gets its own review" do
      facts = put_in(facts("fail", @amended), [:pull_request, Access.key(:head)], "c0ffee2")
      assert ReviewAgain.again(CodeReviewPassed, facts) == nil
    end

    test "a review with no digest asks for nothing" do
      facts = put_in(facts("fail", @amended), [:code_review, Access.key(:spec)], nil)
      assert ReviewAgain.again(CodeReviewPassed, facts) == nil
    end

    test "a time of the change that does not parse asks for nothing" do
      facts = put_in(facts("fail", @amended), [:card, Access.key(:updated_at)], "not a time")
      assert ReviewAgain.again(CodeReviewPassed, facts) == nil
    end

    test "a request of the Owner or the TechLead comes first" do
      facts = Map.put(facts("fail", @amended), :run_again, %{CodeReviewPassed => "1797830000"})
      assert ReviewAgain.again(CodeReviewPassed, facts) == "1797830000"
    end
  end

  # The Facts of a Card whose review of c0ffee1 read @text and gave `verdict`, with `body` its text now.
  defp facts(verdict, body) do
    %{
      card: %Card{card: "c#1", body: body, updated_at: @edited},
      pull_request: %PullRequest{card: "c#1", number: 1, head: "c0ffee1"},
      code_review: %Review{
        card: "c#1",
        commit: "c0ffee1",
        round: 1,
        verdict: verdict,
        blocking: if(verdict == "pass", do: [], else: ["DOD 1"]),
        spec: Review.spec_digest(@text)
      }
    }
  end
end
