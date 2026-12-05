defmodule Conductor.Features.Conductor210Test do
  # dendral/conductor#210: once a week the TechLead gets the list of code that the code review scored lowest, so the
  # Owner can pick what to refactor. Each Card of the week gets a review comment with its Score row on the test GitHost
  # (test/support/adapters/git_host/fake.ex); the GitHost Sensor reads it, and one Poller pass at a fixed time records
  # the Score rows. The first pass of the next week is the weekly pass. The TechLead reads the refactor list Query
  # through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-210.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # Wed 2026-12-02, 10:00 AM EST: a day of the week 2026-W49.
  @in_week ~U[2026-12-02 15:00:00Z]
  # Mon 2026-12-07, 10:00 AM EST: the first pass of the next week.
  @next_week ~U[2026-12-07 15:00:00Z]
  # Mon 2026-11-02: a pass weeks before, which records the Score rows that earlier tests left waiting in the
  # StateKeeper, so none of them falls in the week 2026-W49.
  @weeks_before ~U[2026-11-02 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    start_supervised!(Conductor.FakeEngineer)
    :ok = StopsPass.run(@weeks_before)
    {:ok, %{conn: build_conn()}}
  end

  # A Card whose pull request changes `files`, with one code review of the Score `score` and its reason.
  defp reviewed(score, files) do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    Fake.open_pull_request(card, "commit-#{score}")
    Fake.set_files(card, files)

    review = %{
      rows: [],
      score: {"#{score}", "Score #{score}: the reason of the Reviewer."},
      round: 1,
      blocking: [],
      verdict: "pass"
    }

    :ok = Fake.add_comment(card, Comment.text(review, "commit-#{score}", "v1:x"))
    :ok = GitHost.read(card)
    card
  end

  defp refactor_list(conn) do
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())
    json_response(get(tech_lead, "/api/queries/refactor_list"), 200)
  end

  # Scenario: The weekly list names the lowest Scores

  defgiven ~r/^three code reviews of the week with Scores 5, 7 and 9\z/, _, _context do
    cards =
      for {score, file} <- [{9, "lib/nine.ex"}, {5, "lib/five.ex"}, {7, "lib/seven.ex"}],
          into: %{},
          do: {score, reviewed(score, [file])}

    :ok = StopsPass.run(@in_week)
    {:ok, %{cards: cards}}
  end

  defwhen ~r/^the weekly pass runs\z/, _, _context do
    :ok = StopsPass.run(@next_week)
  end

  defthen ~r/^the TechLead's list names the code of Score 5 first, with its reason\z/,
          _,
          %{conn: conn, cards: cards} do
    assert %{"week" => "2026-W49", "items" => items} = refactor_list(conn)
    assert Enum.map(items, & &1["score"]) == [5, 7, 9]

    assert [%{"card" => card, "files" => ["lib/five.ex"], "reason" => reason} | _rest] = items
    assert card == cards[5]
    assert reason == "Score 5: the reason of the Reviewer."

    # A second weekly pass in the same week saves no second list: the week is the list's fingerprint.
    :ok = StopsPass.run(DateTime.add(@next_week, 10, :second))
    assert lists_of("2026-W49") == 1
    assert %{"week" => "2026-W49", "items" => ^items} = refactor_list(conn)
    :ok
  end

  defp lists_of(week) do
    %{rows: [[count]]} = Repo.query!("select count(*) from refactor_lists where week = ?", [week])
    count
  end

  # Scenario: An empty week gives an empty list

  defgiven ~r/^no code review this week\z/, _, _context do
    :ok = StopsPass.run(@in_week)
    # The StateKeeper keeps the Cards of earlier tests, whose Stops may pick Commands at a pass.
    {:ok, %{earlier: Map.keys(:sys.get_state(StateKeeper).cards)}}
  end

  defthen ~r/^the list is empty and no Command runs\z/, _, %{conn: conn, earlier: earlier} do
    assert %{"week" => "2026-W49", "items" => []} = refactor_list(conn)
    assert for(job <- Repo.all(Oban.Job), job.args["card"] not in earlier, do: job.args) == []
    :ok
  end
end
