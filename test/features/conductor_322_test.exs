defmodule Conductor.Features.Conductor322Test do
  # dendral/conductor#322: a request to run CodeReviewPassed again reviews the same commit once more, and without a
  # request a saved review is never sampled again. It drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as the test of conductor#204 does; the test Reviewer
  # (test/support/fake_reviewer.ex) passes each review. The TechLead sends the Command through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-322.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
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

  # A Card whose text passes SpecValid (conductor#199).
  @text CardText.valid(
          story: @story,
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

  # The test Reviewer and the test AI Session start first, then the Gitea twin, as the GitHost of the app's config.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeReviewer)
    start_supervised!(FakeAISession)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    # The API reads the time from the StateKeeper (conductor#126).
    Conductor.Test.APIRequests.clock_fact()
  end

  # Scenario: The TechLead runs CodeReviewPassed again on a reviewed commit

  defgiven ~r/^a Card whose pull request head has a failed code review\z/, _, _ do
    # A review of c0ffee1 whose budget is spent: the Card waits in Build for the Owner, where CodeReviewPassed stops it
    # since conductor#630, and no fix runs.
    card = reviewed_card("verdict=stop", "round=3 blocking=DOD 2")
    assert StateKeeperReads.stage(card) == :build
    assert FakeReviewer.calls(card) == []
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead calls run_check_again for the Card and CodeReviewPassed\z/,
          _,
          %{card: card} do
    reply =
      build_conn()
      |> as(LinuxUserHeader.conductor(), Tokens.tech_lead())
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> post(
        "/api/commands/run_check_again",
        Jason.encode!(%{card: card, check: "CodeReviewPassed"})
      )

    assert %{"ran_again" => "CodeReviewPassed"} = json_response(reply, 202)
    ticks(card, 2)
    {:ok, %{}}
  end

  defthen ~r/^Conductor posts a new code review of that commit on the Card\z/,
          _,
          %{card: card} do
    # One request gives one review: the second tick reviews nothing more.
    assert length(FakeReviewer.calls(card)) == 1
    assert [_stop, again] = reviews(card)
    assert again =~ "commit=c0ffee1 "
    assert again =~ "round=2 blocking= verdict=pass"
  end

  # Scenario: A review is not repeated without a request

  defgiven ~r/^a Card whose pull request head has a code review\z/, _, _ do
    {:ok, %{card: reviewed_card("verdict=stop", "round=3 blocking=DOD 2")}}
  end

  defwhen ~r/^the Card changes with no request to run a Check again\z/, _, %{card: card} do
    Twin.write_card(
      card,
      CardText.valid(
        story: @story,
        put: %{"Success Criteria" => "- The report names the Card in its second line. Test: unit"}
      )
    )

    ticks(card, 2)
    {:ok, %{}}
  end

  defthen ~r/^Conductor posts no new code review of that commit\z/, _, %{card: card} do
    assert FakeReviewer.calls(card) == []
    assert [_only] = reviews(card)
  end

  # A reversible Card in Build whose pull request at c0ffee1 passed CI, and which has one code review of c0ffee1 that
  # Conductor wrote, with `verdict` and `rest` in its marker.
  defp reviewed_card(verdict, rest) do
    card = Twin.add_card("again-review-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")

    :ok =
      GitHost.add_comment(
        card,
        "A saved review.\n\n<!-- code-review commit=c0ffee1 inputs=saved #{rest} #{verdict} -->"
      )

    ticks(card, 3)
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
