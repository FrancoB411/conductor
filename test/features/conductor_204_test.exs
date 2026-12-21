defmodule Conductor.Features.Conductor204Test do
  # dendral/conductor#204: the Owner or the TechLead runs any Check of a Card again with one Command, and each TechLead
  # session knows the Command. The first scenario drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#165 do; the test Reviewer
  # (test/support/fake_reviewer.ex) times out on the first review, as a model call can. The TechLead and the Engineer
  # send the Command through the real Endpoint, with their tokens.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-204.feature"

  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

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

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    {:ok, %{conn: build_conn()}}
  end

  # Scenario: The TechLead runs the code review again

  defgiven ~r/^a green Card in Build whose saved CodeReviewPassed result came from a timed-out call\z/,
           _,
           _ do
    card = green_card()
    FakeReviewer.answer(card, {:error, :timeout})
    ticks(card, 3)

    # The call timed out: no review comment, and the saved result of CodeReviewPassed is Wait. Later passes reuse it,
    # and ObanUniqueJob drops a second review of the same commit, so the Card waits.
    assert reviews(card) == []
    assert %{result: :wait, fingerprint: saved} = StateKeeperReads.results(card)[CodeReviewPassed]
    ticks(card, 2)
    assert length(FakeReviewer.calls(card)) == 1
    # The Card waits in Build, where CodeReviewPassed stops it since conductor#630.
    assert StateKeeperReads.stage(card) == :build
    {:ok, %{card: card, saved: saved}}
  end

  defwhen ~r/^the TechLead sends the Command to run CodeReviewPassed again for that Card\z/,
          _,
          %{conn: conn, card: card} do
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())
    reply = run_again(tech_lead, card, "CodeReviewPassed")
    {:ok, %{reply: reply}}
  end

  defthen ~r/^Conductor drops the saved result and the review runs once more\z/,
          _,
          %{card: card, saved: saved, reply: reply} do
    assert %{"ran_again" => "CodeReviewPassed", "card" => ^card} = json_response(reply, 202)
    refute StateKeeperReads.results(card)[CodeReviewPassed].fingerprint == saved

    # One Poller pass runs the review again: the Reviewer answers this time.
    tick(card)
    assert length(FakeReviewer.calls(card)) == 2
    assert [review] = reviews(card)
    assert review =~ "verdict=pass"

    # The next pass reads the review, and the Card merges.
    tick(card)
    assert %{merged: true} = Twin.pull_request(card)
  end

  # Scenario: An Engineer may not run it

  defgiven ~r/^an Engineer's Account\z/, _, %{conn: conn} do
    card = card_in("Build")

    {:ok,
     %{card: card, engineer: as(conn, LinuxUserHeader.card_user(card), TokenFiles.engineer(card))}}
  end

  defwhen ~r/^it sends the same Command\z/, _, %{engineer: engineer, card: card} do
    {:ok, %{reply: run_again(engineer, card, "CodeReviewPassed")}}
  end

  defthen ~r/^the Authorizer refuses it and names the rule\z/, _, %{reply: reply, card: card} do
    assert %{"error" => "forbidden", "reason" => reason} = json_response(reply, 403)
    assert reason == "the Role engineer may not run_check_again on #{card}"
    # The facts of the Card hold no request to run a Check again.
    refute Map.has_key?(StateKeeperReads.facts(card), :run_again)
  end

  defp run_again(conn, card, check) do
    conn
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> post("/api/commands/run_check_again", Jason.encode!(%{card: card, check: check}))
  end

  # A reversible Card of its own repository with @text, moved into Build by the Owner, whose pull request at c0ffee1
  # passed CI.
  defp green_card do
    card = Twin.add_card("again-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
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
