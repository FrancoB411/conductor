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
  alias Conductor.Inputs.Sensors.GitHost.MarkerReader

  @pass "<!-- code-review commit=c0ffee1 inputs=v1:x round=1 blocking= verdict=pass -->"
  @fail "<!-- code-review commit=c0ffee1 inputs=v1:y round=1 blocking=DOD 2 verdict=fail -->"

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    {:ok, card: Twin.add_card()}
  end

  test "a Card with no review comment has no review", %{card: card} do
    assert MarkerReader.code_review(card) == {:ok, nil}
  end

  test "the newest review comment of Conductor's account gives the review", %{card: card} do
    :ok = Gitea.add_comment(card, "Review one.\n" <> @fail)
    :ok = Gitea.add_comment(card, "A comment with no marker.")

    assert MarkerReader.code_review(card) ==
             {:ok,
              %CodeReview{
                card: card,
                commit: "c0ffee1",
                round: 1,
                blocking: ["DOD 2"],
                verdict: "fail"
              }}
  end

  test "a marker that another account writes is never read", %{card: card} do
    :ok = Gitea.add_comment(card, @fail)
    Twin.comment(card, "I fixed it.\n" <> @pass, "engineer-165")

    assert {:ok, %CodeReview{verdict: "fail"}} = MarkerReader.code_review(card)
  end
end
