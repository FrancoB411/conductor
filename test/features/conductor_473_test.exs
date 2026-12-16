defmodule Conductor.Features.Conductor473Test do
  # dendral/conductor#473: a request to run CodeReviewPassed again on a Card whose review failed, so that Conductor
  # moved it back to Build, runs the code review again on the same commit, and the new review gates the Card. A request
  # that runs nothing says why. It drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as the test of conductor#322 does. The TechLead sends the Command
  # through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-473.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  @story """
  Feature: The Owner reads the report
    Scenario: The report names the Card
      Given a Card
      When the report runs
      Then the report holds it
  """

  # A Card whose text passes SpecValid (conductor#199), with the Definition of Done line that the review fails.
  @text CardText.valid(
          story: @story,
          put: %{
            "Success Criteria" =>
              "- The report names the Card in its first line. Test: unit\n- The report lists each test of the Card. Test: unit"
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
    # The API reads the time from the StateKeeper (conductor#126).
    Conductor.Test.APIRequests.clock_fact()
  end

  # Scenario: The review runs again on the same commit

  defgiven ~r/^a Card whose code review failed on its newest commit and that Conductor moved back to Build\z/,
           _,
           _ do
    card = green_card()
    FakeReviewer.answer(card, @fail_dod_2)
    ticks(card, 3)

    assert [review] = reviews(card)
    assert review =~ "commit=c0ffee1 "
    assert review =~ "round=1 blocking=DOD 2 verdict=fail"
    assert StateKeeperReads.stage(card) == :build
    assert [{^card, _prompt}] = FakeAISession.fresh_start_prompts()
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead runs CodeReviewPassed again\z/, _, %{card: card} do
    reply = run_again(card, "CodeReviewPassed")
    ticks(card, 2)
    {:ok, %{reply: reply}}
  end

  defthen ~r/^the Action log shows a review_code of that commit, and the statuses show its result\z/,
          _,
          %{card: card, reply: reply} do
    assert %{"ran_again" => "CodeReviewPassed"} = json_response(reply, 202)

    # One request gives one more review of the same commit, with no new commit: the test Reviewer passes it.
    assert length(FakeReviewer.calls(card)) == 2
    assert [_failed, again] = reviews(card)
    assert again =~ "commit=c0ffee1 "
    assert again =~ "round=2 blocking= verdict=pass"

    {:ok, actions} = StateKeeper.actions_of(card)
    reviews = for %{command: "review_code"} = action <- actions, do: action
    assert [_first, %{reason: reason, result: "done"}] = reviews
    assert reason =~ "again"

    # The new review passes, so the Card goes on past Build, and the statuses show it.
    assert %{"conductor/ReviewNotFailed" => "success", "conductor/CodeReviewPassed" => "success"} =
             Twin.statuses(card)

    refute StateKeeperReads.stage(card) == :build
  end

  # Scenario: A run again that cannot run says why

  # The Card's CI failed on its newest commit, so CodeReviewPassed is not reached and its fix cannot run.
  defgiven ~r/^a run again that Conductor cannot carry out\z/, _, _ do
    card = Twin.add_card("again-red-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "failure")
    ticks(card, 2)
    assert StateKeeperReads.stage(card) == :build
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead runs the Check again\z/, _, %{card: card} do
    reply = run_again(card, "CodeReviewPassed")
    ticks(card, 2)
    {:ok, %{reply: reply}}
  end

  defthen ~r/^the answer of run_check_again names the reason, not "ran_again"\z/,
          _,
          %{card: card, reply: reply} do
    answer = json_response(reply, 409)
    refute Map.has_key?(answer, "ran_again")
    assert %{"not_run" => "CodeReviewPassed", "card" => ^card, "reason" => reason} = answer
    assert reason =~ "CIGreen"
    assert FakeReviewer.calls(card) == []
  end

  # Beyond the scenarios: the Rule this Card keeps. Each Check stops a Card until it passes
  # (guides/architecture/card-lifecycle.md), so a review that runs again and fails again keeps the Card in Build.
  test "A failed review that ran again gates the Card" do
    card = green_card()
    FakeReviewer.answer(card, @fail_dod_2)
    ticks(card, 3)
    assert StateKeeperReads.stage(card) == :build

    FakeReviewer.answer(card, @fail_dod_2)
    reply = run_again(card, "CodeReviewPassed")
    assert %{"ran_again" => "CodeReviewPassed"} = json_response(reply, 202)
    ticks(card, 3)

    assert [_failed, again] = reviews(card)
    assert again =~ "commit=c0ffee1 "
    assert again =~ "round=2 blocking=DOD 2 verdict=fail"
    assert length(FakeReviewer.calls(card)) == 2

    assert StateKeeperReads.stage(card) == :build
    assert %{merged: false} = Twin.pull_request(card)
    assert %{"conductor/ReviewNotFailed" => "failure"} = Twin.statuses(card)

    # One Fresh Start for each failed review: the second review of the same commit gives one more.
    assert [{^card, _first}, {^card, second}] = FakeAISession.fresh_start_prompts()
    assert second =~ "code-review comment of commit c0ffee1"

    # A later tick reviews nothing again: the new review answered the request.
    ticks(card, 2)
    assert length(FakeReviewer.calls(card)) == 2
    assert length(FakeAISession.fresh_start_prompts()) == 2
  end

  # The TechLead sends run_check_again for `check` of `card` through the Endpoint.
  defp run_again(card, check) do
    build_conn()
    |> as(LinuxUserHeader.conductor(), Tokens.tech_lead())
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> post("/api/commands/run_check_again", Jason.encode!(%{card: card, check: check}))
  end

  # A reversible Card in Build whose pull request at c0ffee1 passed CI, with no review yet.
  defp green_card do
    card = Twin.add_card("again-failed-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    # The Engineer ends its turn, so a Fresh Start types at once (conductor#274).
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    card
  end

  defp reviews(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
