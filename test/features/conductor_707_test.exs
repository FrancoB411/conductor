defmodule Conductor.Features.Conductor707Test do
  # dendral/conductor#707: a change of the Card's text costs one review of the newest commit and no fix try. The
  # request is keyed with the digest of the new text, so a comment on the Card, which moves the Card's `updated_at`
  # too, asks for no other review. The round counts the reviewed commits, so only a push spends a fix try. It drives
  # the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as the tests of
  # conductor#651 do.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-707.feature"

  import Conductor.Inputs.ReviewTicks

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @criteria "- The report names the Card in its first line. Test: unit\n- The report lists each test of the Card. Test: unit"

  # A Card whose text passes SpecValid (conductor#199), with the Definition of Done line that each review fails, and
  # two later texts of it with the same checklist.
  @text CardText.valid(put: %{"Success Criteria" => @criteria})
  @changed CardText.valid(
             put: %{"Success Criteria" => @criteria, "Why It Matters" => "The TechLead answered."}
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

  # A verified Fail on DOD 2: its quote is the DOD 2 line, and it names a new line of the diff.
  @fail_dod_2 """
  | Row | Result | Quote | Where | Reason |
  | --- | --- | --- | --- | --- |
  | DOD 1 | Pass | | | |
  | DOD 2 | Fail | The report lists each test of the Card. | lib/report.ex:2 | It lists the Card only. |
  | SCORE | 6 | | | The list of tests is missing. |
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: Comments arrive while the review of a changed Card runs

  defgiven ~r/^a failed review of the newest commit of a Card\z/, _, _ do
    {:ok, %{card: failed_card("comments")}}
  end

  # The StateKeeper reads the new text and queues its review; the job has not run yet.
  defgiven ~r/^the TechLead changed the Card's text, so a review of the new text runs\z/,
           _,
           %{card: card} do
    FakeReviewer.answer(card, @fail_dod_2)
    Twin.write_card(card, @changed)
    read(card)
    assert [_failed] = reviews(card)
    :ok
  end

  defwhen ~r/^two comments arrive on the Card before that review ends\z/, _, %{card: card} do
    before = StateKeeper.card(card).updated_at

    for text <- ["The TechLead answers.", "Conductor names the changed Card."] do
      Twin.comment(card, text, "dendral-tech-lead")
      read(card)
    end

    assert StateKeeper.card(card).updated_at > before
    ticks(card, 3)
    :ok
  end

  defthen ~r/^Conductor runs no other review of that commit\z/, _, %{card: card} do
    assert %{head: "c0ffee1"} = Twin.pull_request(card)
    assert length(FakeReviewer.calls(card)) == 2
    assert [_failed, again] = reviews(card)
    assert again =~ "again=#{CodeReview.spec_digest(@changed)} -->"
  end

  # Scenario: A review with no push spends no fix try

  defgiven ~r/^a failed review of the newest commit of a Card, with 2 fix tries left\z/, _, _ do
    {:ok, %{card: failed_card("no-push")}}
  end

  defwhen ~r/^the TechLead changes the Card's text and the review of the new text fails\z/,
          _,
          %{card: card} do
    FakeReviewer.answer(card, @fail_dod_2)
    Twin.write_card(card, @changed)
    ticks(card, 3)
    assert [_first, _again] = reviews(card)
    :ok
  end

  # The next push gets round 2, a fail: the Engineer has one more try after it.
  defthen ~r/^the Engineer still has 2 fix tries\z/, _, %{card: card} do
    again = List.last(reviews(card))
    push_and_fail(card, "c0ffee2")
    assert List.last(reviews(card)) =~ "round=2 blocking=DOD 2 verdict=fail"
    {:ok, %{again: again}}
  end

  defthen ~r/^the verdict is fail, not stop\z/, _, %{again: again} do
    assert again =~ "commit=c0ffee1 "
    assert again =~ "round=1 blocking=DOD 2 verdict=fail"
  end

  # Scenario: A push spends a fix try

  defgiven ~r/^three commits of a Card\z/, _, _ do
    {:ok, %{commits: ["c0ffee1", "c0ffee2", "c0ffee3"]}}
  end

  defwhen ~r/^the review of each commit blocks on the same row\z/, _, %{
    commits: [_first | later]
  } do
    card = failed_card("push")
    for commit <- later, do: push_and_fail(card, commit)
    {:ok, %{card: card}}
  end

  defthen ~r/^the third review gives stop\z/, _, %{card: card, commits: commits} do
    reviews = reviews(card)
    verdicts = ["round=1 ", "round=2 ", "round=3 "]
    assert length(reviews) == 3

    for {review, {commit, round}} <- Enum.zip(reviews, Enum.zip(commits, verdicts)) do
      assert review =~ "commit=#{commit} "
      assert review =~ round
      assert review =~ "blocking=DOD 2 "
    end

    assert List.last(reviews) =~ "verdict=stop"
  end

  # Beyond the scenarios: the TechLead takes a change back. A review of the commit read that text before, so no other
  # review runs, and the Card stays in Build with its failed review.
  test "A change back to a text that a review of the commit read runs no review" do
    card = failed_card("back")
    FakeReviewer.answer(card, @fail_dod_2)
    Twin.write_card(card, @changed)
    ticks(card, 3)
    assert length(reviews(card)) == 2

    for text <- [@text, @changed, @text] do
      Twin.write_card(card, text)
      ticks(card, 2)
    end

    assert length(FakeReviewer.calls(card)) == 2
    assert StateKeeperReads.stage(card) == :build
  end

  # One read of the Card by the GitHost Sensor. The Commands that it picks wait in the job queue.
  defp read(card), do: :ok = Conductor.Inputs.Sensors.GitHost.read(card)

  # A Card in Build whose pull request at c0ffee1 passed CI, and whose first review failed on DOD 2.
  defp failed_card(name) do
    card = Twin.add_card("#{name}-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    # The Engineer ends its turn, so a Fresh Start types at once (conductor#274).
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    FakeReviewer.answer(card, @fail_dod_2)
    tick_until_review(card, 5)
    # The walk reads the failed review and moves the Card back to Build.
    tick(card)
    assert [review] = reviews(card)
    assert review =~ "round=1 blocking=DOD 2 verdict=fail"
    assert StateKeeperReads.stage(card) == :build
    card
  end

  # The Engineer pushes `commit`, its CI passes, and its review fails on DOD 2.
  defp push_and_fail(card, commit) do
    FakeReviewer.answer(card, @fail_dod_2)
    Twin.push(card, commit, @diff)
    Twin.ci(card, "success")
    ticks(card, 3)
    assert List.last(reviews(card)) =~ "commit=#{commit} "
  end
end
