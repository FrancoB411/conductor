defmodule Conductor.Features.Conductor59Test do
  # dendral/conductor#59: Conductor writes each Command that it runs, with its Reason, into the Action log of the Card,
  # and the Owner and the TechLead read it with the query `action_log`. The steps drive the real Gitea Adapter through
  # the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#165 and conductor#204 do;
  # the test Reviewer (test/support/fake_reviewer.ex) gives the answer of each code review. The Owner and the TechLead
  # read the log through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-59.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Ecto.Query, only: [from: 2]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Clock
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Test.ApprovalComments
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # A Card whose text passes SpecValid (conductor#199), with one scenario and two Definition of Done lines.
  @text CardText.valid(
          story: """
          Feature: The Owner reads the report
            Scenario: The report names the Card
              Given a Card
              When the report runs
              Then the report holds it
          """,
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

  @moved_back "Moved back to Build: the branch at commit c0ffee1 is behind master."

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Each entry of the Action log gets the time of the last Clock Fact.
  setup do
    :ok = Conductor.Test.APIRequests.clock_fact()
    {:ok, %{conn: build_conn()}}
  end

  # Scenario: A move to the next Stage has a reason in the log

  defgiven ~r/^a Card in Build\z/, _, _ do
    card = card_in_build()
    assert StateKeeperReads.stage(card) == :build
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor moves the Card to Review\z/, _, %{card: card} do
    open_green_pull_request(card)

    # The code review runs in Build right after the green CI, and the next tick reads its Pass (conductor#630).
    ticks(card, 2)
    assert Twin.column(card) == "Review"
    :ok
  end

  defthen ~r/^the log has one line for the move, with the Card, the time, the old Stage, the new Stage and the reason\z/,
          _,
          %{conn: conn, card: card} do
    assert %{"card" => ^card, "actions" => actions} = action_log(conn, tech_lead(conn), card)
    assert [move] = Enum.filter(actions, &(&1["command"] == "move_card"))

    assert move["reason"] ==
             "Moved from Build to Review: each Check of BuildToReview passed on commit c0ffee1."

    assert move["result"] == "done"
    assert {:ok, _at, 0} = DateTime.from_iso8601(move["at"])
  end

  # Scenario: A move back has a reason in the log

  # Since conductor#630 the code review passes before Review, and a later review only shrinks its blocking rows, so a
  # failed review never moves a Card back from Review. A branch behind master does: master moves while the Card waits
  # in Review on the Owner's merge, and the walk fails at MasterCurrent.
  defgiven ~r/^a Card in Review whose branch falls behind master\z/, _, _ do
    {:ok, %{card: card_in_review()}}
  end

  defwhen ~r/^Conductor moves the Card back to an earlier Stage\z/, _, %{card: card} do
    Twin.move_master(card)
    tick(card)
    assert StateKeeperReads.stage(card) == :build
    :ok
  end

  defthen ~r/^the log has one line for the move, and its reason names the failed Check\z/,
          _,
          %{conn: conn, card: card} do
    %{"actions" => actions} = action_log(conn, tech_lead(conn), card)
    assert [back] = Enum.filter(actions, &String.starts_with?(&1["reason"], "Moved back"))
    assert back["reason"] == @moved_back
    assert back["result"] == "done"

    # One comment on the Card tells the move back; the Board column stays in Review.
    assert [comment] = Enum.filter(Twin.comments(card), &(&1 =~ "Moved back"))
    assert comment =~ @moved_back
    assert Twin.column(card) == "Review"
  end

  # Scenario: Each other action has a reason in the log

  defgiven ~r/^a Card\z/, _, _ do
    card = Twin.add_card("log-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor runs any Command on the Card\z/, _, %{card: card} do
    before = Twin.comments(card)
    # The move into Build starts the Engineer; the pull request gets its Check results posted.
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    tick(card)
    {:ok, %{before: before}}
  end

  defthen ~r/^the log has one line for the Command, with its reason\z/,
          _,
          %{conn: conn, card: card, before: before} do
    %{"actions" => actions} = action_log(conn, tech_lead(conn), card)
    commands = Enum.map(actions, & &1["command"])
    assert "start_engineer" in commands
    assert "post_checks" in commands

    # One entry for each job that ran, each with one plain sentence.
    assert Enum.sort(commands) == Enum.sort(ran_jobs(card))

    for %{"reason" => reason} <- actions do
      assert reason =~ ~r/^[A-Z][^\n]{0,198}\.\z/
      refute reason =~ "No reason"
    end

    # No action but a move back posts a comment because of the log.
    assert length(ApprovalComments.others(Twin.comments(card))) ==
             length(ApprovalComments.others(before))
  end

  # Scenario: The Owner and the TechLead read the log of one Card

  defgiven ~r/^a Card that Conductor moved two times\z/, _, _ do
    card = card_in_review()

    # One second passes between the two moves, so the time of each entry shows the order. Each entry keeps whole
    # seconds, so one second is enough. A longer jump makes a Stop that an earlier test left in the StateKeeper show,
    # and a shown pull-request-unlinked Stop crashes the StateKeeper on master (reported on conductor#59).
    clock_ahead(1)
    Twin.move_master(card)
    tick(card)
    assert StateKeeperReads.stage(card) == :build
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Owner or the TechLead reads the log of the Card\z/,
          _,
          %{conn: conn, card: card} do
    owner = as(conn, LinuxUserHeader.owner(), nil)
    {:ok, %{logs: [action_log(conn, owner, card), action_log(conn, tech_lead(conn), card)]}}
  end

  defthen ~r/^each move shows once, in time order, with its reason\z/,
          _,
          %{logs: [owner_log, tech_lead_log]} do
    assert owner_log == tech_lead_log

    moves =
      for %{"reason" => reason, "at" => at} <- owner_log["actions"],
          String.starts_with?(reason, "Moved"),
          do: {reason, at}

    assert [
             {"Moved from Build to Review: each Check of BuildToReview passed on commit c0ffee1.",
              moved_at},
             {@moved_back, moved_back_at}
           ] = moves

    assert DateTime.compare(at(moved_at), at(moved_back_at)) == :lt
    times = Enum.map(owner_log["actions"], &at(&1["at"]))
    assert times == Enum.sort(times, DateTime)
  end

  defp tech_lead(conn), do: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())

  defp action_log(_conn, caller, card),
    do: json_response(get(caller, "/api/queries/action_log", %{card: card}), 200)

  # The name of each Command of `card` whose job ran.
  defp ran_jobs(card) do
    Repo.all(
      from(job in "oban_jobs",
        where: job.state == "completed",
        where: fragment("json_extract(?, '$.card')", job.args) == ^card,
        select: fragment("json_extract(?, '$.command')", job.args)
      )
    )
  end

  # A reversible Card of its own repository with @text, moved into Build by the Owner.
  defp card_in_build do
    card = Twin.add_card("log-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    card
  end

  # Its pull request at c0ffee1, with @diff, passed CI.
  defp open_green_pull_request(card) do
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
  end

  # A Card in Review: its pull request at c0ffee1 passed CI, and its code review passed (conductor#630). The Card is
  # Irreversible, so it waits in Review on the Owner's merge (conductor#84), and no tick merges it.
  defp card_in_review do
    card = card_in_build()
    Twin.label(card, "change/irreversible")
    open_green_pull_request(card)
    ticks(card, 2)
    assert Twin.column(card) == "Review"
    card
  end

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  defp at(text) do
    {:ok, at, 0} = DateTime.from_iso8601(text)
    at
  end

  # A Clock Fact `seconds` after now: each later entry of the Action log gets its time.
  defp clock_ahead(seconds) do
    now = DateTime.add(DateTime.truncate(DateTime.utc_now(), :second), seconds)
    :ok = StateKeeper.update_time(%Clock{now: now})
    _state = :sys.get_state(StateKeeper)
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
