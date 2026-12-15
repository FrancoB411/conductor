defmodule Conductor.Adapters.GitHost.Gitea.PostStatusTest do
  # dendral/conductor#54: the Gitea Adapter posts the result of a Check as the commit status `conductor/<Check>`, and
  # its CI result never counts a `conductor/` status. Each test has its own test org of the Gitea twin, so the tests are
  # async.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  setup do
    Twin.new_org()
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1")
    {:ok, card: card}
  end

  test "Pass and Fail are success and failure, with the description pass and fail", %{card: card} do
    assert Gitea.post_status(card, "c0ffee1", "PullRequestOpen", :pass) == :ok
    assert Gitea.post_status(card, "c0ffee1", "CIGreen", :fail) == :ok

    assert Twin.statuses(card) == %{
             "conductor/PullRequestOpen" => "success",
             "conductor/CIGreen" => "failure"
           }

    assert Twin.descriptions(card) == %{
             "conductor/PullRequestOpen" => "pass",
             "conductor/CIGreen" => "fail"
           }
  end

  # dendral/conductor#470: a Check that waits on CI or other outside work is yellow on the commit, never red.
  test "Wait is pending, with the description waits", %{card: card} do
    assert Gitea.post_status(card, "c0ffee1", "CIEnded", :wait) == :ok
    assert Twin.statuses(card) == %{"conductor/CIEnded" => "pending"}
    assert Twin.descriptions(card) == %{"conductor/CIEnded" => "waits"}
  end

  test "a Score of 8 of 10 with a Threshold of 7 is success, with the description 8/10, pass", %{
    card: card
  } do
    assert Gitea.post_status(card, "c0ffee1", "CodeReviewPassed", %{
             score: 8,
             max: 10,
             threshold: 7
           }) == :ok

    assert Twin.statuses(card) == %{"conductor/CodeReviewPassed" => "success"}
    assert Twin.descriptions(card) == %{"conductor/CodeReviewPassed" => "8/10, pass"}

    assert Gitea.post_status(card, "c0ffee1", "CodeReviewPassed", %{
             score: 6,
             max: 10,
             threshold: 7
           }) == :ok

    assert Twin.statuses(card) == %{"conductor/CodeReviewPassed" => "failure"}
    assert Twin.descriptions(card) == %{"conductor/CodeReviewPassed" => "6/10, fail"}
  end

  test "a Check out of its budget is the state error", %{card: card} do
    assert Gitea.post_status(card, "c0ffee1", "CodeReviewPassed", :out_of_budget) == :ok
    assert Twin.statuses(card) == %{"conductor/CodeReviewPassed" => "error"}
    assert Twin.descriptions(card) == %{"conductor/CodeReviewPassed" => "out of budget"}
  end

  test "a post that Gitea refuses is an error that names Gitea's answer", %{card: card} do
    Twin.fail(card, :post_status, 500)

    assert {:error, "Gitea answered 500" <> _rest} =
             Gitea.post_status(card, "c0ffee1", "CIGreen", :fail)

    assert Twin.statuses(card) == %{}
  end

  test "the CI result leaves out each conductor/ status, also one that links to a Gitea Actions job",
       %{card: card} do
    Twin.ci(card, "success")
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    [repo, _number] = String.split(card, "#")

    Twin.post_status(
      card,
      "conductor/CIGreen",
      "failure",
      "/#{org}/#{repo}/actions/runs/2/jobs/3"
    )

    assert {:ok, %{ci: "success"}} = Gitea.pull_request(card)
  end
end
