defmodule Conductor.Inputs.Sensors.GitHost.MarkerReaderTest do
  @moduledoc """
  The MarkerReader reads the code review of a Card only from the comments of Conductor's own account
  (dendral/conductor#165): a marker that an Engineer writes never passes a review. The steps drive the real Gitea
  Adapter through the Gitea twin.
  """

  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.ReviewScores
  alias Conductor.Inputs.Sensors.GitHost.MarkerReader

  @pass "<!-- code-review commit=c0ffee1 inputs=v1:x round=1 blocking= verdict=pass -->"
  @fail "<!-- code-review commit=c0ffee1 inputs=v1:y round=1 blocking=DOD 2 verdict=fail -->"

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    {:ok, card: Twin.add_card()}
  end

  test "a Card with no review comment has no review", %{card: card} do
    assert {:ok, %{review: nil, scores: %ReviewScores{scores: []}}} =
             MarkerReader.read(card, "", [])
  end

  test "the newest review comment of Conductor's account gives the review", %{card: card} do
    :ok = Gitea.add_comment(card, "Review one.\n" <> @fail)
    :ok = Gitea.add_comment(card, "A comment with no marker.")

    assert {:ok, %{review: review}} = MarkerReader.read(card, "", [])

    assert review == %CodeReview{
             card: card,
             commit: "c0ffee1",
             round: 1,
             blocking: ["DOD 2"],
             verdict: "fail",
             inputs: "v1:y"
           }
  end

  test "a marker that another account writes is never read", %{card: card} do
    :ok = Gitea.add_comment(card, @fail)
    Twin.comment(card, "I fixed it.\n" <> @pass, "engineer-165")

    assert {:ok, %{review: %CodeReview{verdict: "fail"}}} = MarkerReader.read(card, "", [])
  end

  test "the Score row of each review comment of Conductor's account gives the Score rows (conductor#210)",
       %{
         card: card
       } do
    :ok = Gitea.add_comment(card, "| SCORE | 6 |  |  |  | Name the module. |\n" <> @fail)
    Twin.comment(card, "| SCORE | 2 |  |  |  | Forged. |\n" <> @pass, "engineer-165")

    assert {:ok, %{review: %CodeReview{verdict: "fail"}, scores: scores}} =
             MarkerReader.read(card, "", [])

    assert scores == %ReviewScores{
             card: card,
             scores: [%{commit: "c0ffee1", round: 1, score: 6, reason: "Name the module."}]
           }
  end
end
