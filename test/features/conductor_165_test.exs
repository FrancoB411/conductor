defmodule Conductor.Features.Conductor165Test do
  # dendral/conductor#165: Conductor reviews each Card's pull request against its Card and the guides before it merges,
  # and the review never loops. The steps drive the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex); the test Reviewer (test/support/fake_reviewer.ex) gives the saved
  # answer of each round, as the AI Coding Tool would.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-165.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Clock
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # The Card's text as the TechLead writes it: its Story with three scenarios, and two Definition of Done lines.
  # A Card whose text passes SpecValid (conductor#199): the text of `CardText.valid/1` with this Story.
  @story """
  Feature: The Owner reads the report
    Scenario: The report names the Card
      Given a Card
      When the report runs
      Then the report holds it
    Scenario: The report lists the tests
      Given a Card
      When the report runs
      Then the report holds it
    Scenario: The report shows the Score
      Given a Card
      When the report runs
      Then the report holds it
  """
  @text CardText.valid(
          story: @story,
          put: %{
            "Success Criteria" =>
              "- The report names the Card in its first line. Test: unit\n- The report lists each test of the Card. Test: unit"
          }
        )

  # The diff of each commit: line 2 of lib/report.ex is new.
  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # The guide section of the checklist, in the twin's dendral/guides repo: its checked by review line makes it a RULE
  # row (conductor#300).
  @testing """
  # Testing

  ## The Scenarios Are the Acceptance Tests

  A Card's scenarios are its acceptance tests: the Card is done when they pass.

  A test must fail when the change is removed.

  (checked by review: the review checks each pull request against its Card's scenarios)
  """

  @pass_all """
  | Row | Result | Quote | Where | Reason |
  | --- | --- | --- | --- | --- |
  | DOD 1 | Pass | | lib/report.ex:2 | The first line names the Card. |
  | DOD 2 | Pass | | lib/report.ex:2 | The report lists the tests. |
  | SCENARIO 1 | Pass | | | |
  | SCENARIO 2 | Pass | | | |
  | SCENARIO 3 | Pass | | | |
  | SCORE | 9 | | | Small and clear; one test per line. |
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
    Twin.commit_file("guides", "testing.md", @testing)
    :ok
  end

  # Scenario: A pull request that meets its Card passes and merges

  defgiven ~r/^a reversible green Card in Build whose diff meets each Definition of Done line\z/,
           _,
           _ do
    card = green_card()
    FakeReviewer.answer(card, @pass_all)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor runs the code review\z/, _, %{card: card} do
    ticks(card, 3)
    :ok
  end

  defthen ~r/^each row is Pass, the Score and its reason are recorded, and Conductor merges the Card\z/,
          _,
          %{card: card} do
    assert [review] = reviews(card)

    assert review =~
             ~r/<!-- code-review commit=c0ffee1 inputs=v1:\w+ spec=v1:\w+ round=1 blocking= verdict=pass -->/

    assert rows(review) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq() == ["Pass"]
    assert review =~ "| SCORE | 9 |"
    assert review =~ "Small and clear; one test per line."
    assert %{merged: true} = Twin.pull_request(card)
    assert StateKeeperReads.stage(card) == :done
    # One review for one commit: the Reviewer ran once.
    assert length(FakeReviewer.calls(card)) == 1
  end

  # Scenario: A finding whose citation does not verify does not block

  defgiven ~r/^a review row Fail whose quoted line is not in the Card, a listed guide rule or the diff\z/,
           _,
           _ do
    card = green_card()

    FakeReviewer.answer(card, """
    | Row | Result | Quote | Where | Reason |
    | --- | --- | --- | --- | --- |
    | DOD 1 | Fail | The report is written in green ink. | lib/report.ex:2 | A made-up rule. |
    | DOD 2 | Fail | The report lists each test of the Card. | lib/report.ex:40 | No such line. |
    | RULE testing.md#the-scenarios-are-the-acceptance-tests | Fail | Every test runs twice. | lib/report.ex:2 | Not in the guide. |
    | SCORE | 7 | | | Fine. |
    """)

    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor records the review\z/, _, %{card: card} do
    ticks(card, 3)
    :ok
  end

  defthen ~r/^the row is advice and the review passes\z/, _, %{card: card} do
    assert [review] = reviews(card)
    assert review =~ "blocking= verdict=pass"
    fails = for [key, "Fail", _quote, _where, kind | _rest] <- rows(review), do: {key, kind}

    assert fails == [
             {"DOD 1", "advice"},
             {"DOD 2", "advice"},
             {"RULE testing.md#the-scenarios-are-the-acceptance-tests", "advice"}
           ]

    assert %{merged: true} = Twin.pull_request(card)
  end

  # Scenario: A blocking finding goes back with the full context

  defgiven ~r/^a review with one verified Fail row on "DOD 2"\z/, _, _ do
    card = green_card()
    FakeReviewer.answer(card, @fail_dod_2)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor records Fail\z/, _, %{card: card} do
    ticks(card, 3)
    :ok
  end

  defthen ~r/^the Engineer gets a Fresh Start that names the review comment\z/, _, %{card: card} do
    assert [review] = reviews(card)
    assert review =~ "round=1 blocking=DOD 2 verdict=fail"
    assert StateKeeperReads.stage(card) == :build
    assert %{merged: false} = Twin.pull_request(card)

    # One Fresh Start, whose prompt holds the first prompt (the Card and AGENTS.md) and names the review comment.
    assert [{^card, prompt}] = FakeAISession.fresh_start_prompts()
    assert prompt =~ "read AGENTS.md"
    assert prompt =~ "code-review comment of commit c0ffee1"
  end

  # Scenario: A later round cannot add a blocking finding

  defgiven ~r/^round 1 blocked only on "DOD 2", and the Engineer fixed "DOD 2"\z/, _, _ do
    card = green_card()
    FakeReviewer.answer(card, @fail_dod_2)
    ticks(card, 3)
    assert [_review] = reviews(card)

    push(card, "c0ffee2")
    {:ok, %{card: card}}
  end

  defwhen ~r/^round 2 gives a verified Fail on "SCENARIO 3"\z/, _, %{card: card} do
    FakeReviewer.answer(card, """
    | Row | Result | Quote | Where | Reason |
    | --- | --- | --- | --- | --- |
    | DOD 2 | Pass | | lib/report.ex:2 | Fixed. |
    | SCENARIO 3 | Fail | Scenario: The report shows the Score | lib/report.ex:2 | No Score yet. |
    | SCORE | 8 | | | Good. |
    """)

    ticks(card, 3)
    :ok
  end

  defthen ~r/^"SCENARIO 3" is advice and Conductor merges the Card\z/, _, %{card: card} do
    assert [_first, second] = reviews(card)
    assert second =~ "commit=c0ffee2"
    assert second =~ "round=2 blocking= verdict=pass"
    assert [["SCENARIO 3", "Fail", _quote, _where, "advice" | _rest]] = fail_rows(second)
    assert %{merged: true} = Twin.pull_request(card)
  end

  # Scenario: A spent budget stops the Card for the TechLead

  defgiven ~r/^a Card whose third review still blocks\z/, _, _ do
    card = green_card()

    for {head, round} <- [{"c0ffee1", 1}, {"c0ffee2", 2}, {"c0ffee3", 3}] do
      if round > 1, do: push(card, head)
      FakeReviewer.answer(card, @fail_dod_2)
      ticks(card, 3)
    end

    {:ok, %{card: card}}
  end

  # conductor#650: the TechLead reads the spent review and decides, so the Stop waits on the TechLead.
  defthen ~r/^Conductor does not merge, and it records a Stop with cause "tech-lead-decision"\z/,
          _,
          %{card: card} do
    assert [_one, _two, third] = reviews(card)
    assert third =~ "round=3 blocking=DOD 2 verdict=stop"
    # Two Fresh Starts, one for each failed try; the spent budget gives none.
    assert length(FakeAISession.fresh_start_prompts()) == 2

    # The Card waits in Build, where CodeReviewPassed stops it since conductor#630, and a later tick reviews nothing
    # again.
    ticks(card, 2)
    assert StateKeeperReads.stage(card) == :build
    assert %{merged: false} = Twin.pull_request(card)
    assert length(FakeReviewer.calls(card)) == 3

    :ok = StateKeeper.update_time(%Clock{now: ~U[2026-12-04 20:00:00Z]})
    assert {:ok, [stop]} = StateKeeper.stops_of(card)
    assert stop.cause == "tech-lead-decision"
    assert stop.ended_at == nil
  end

  # A reversible Card of its own repository with @text, moved into Build by the Owner, whose pull request at c0ffee1
  # passed CI.
  defp green_card do
    card = Twin.add_card("reviews-#{System.unique_integer([:positive])}")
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

  # The Engineer pushes `head`, a fix with the same diff, and CI passes on it.
  defp push(card, head) do
    Twin.push(card, head, @diff)
    Twin.ci(card, "success")
  end

  # The code-review comments on the Card, oldest first.
  defp reviews(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))

  # The cells of each row of the review table of `review`, but its header, its rule line and its Score row.
  defp rows(review) do
    for [cells] <-
          Regex.scan(~r/^\| ((?:DOD|SCENARIO|RULE) .*) \|$/m, review, capture: :all_but_first),
        do: String.split(cells, " | ")
  end

  defp fail_rows(review), do: for([_key, "Fail" | _rest] = row <- rows(review), do: row)

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
