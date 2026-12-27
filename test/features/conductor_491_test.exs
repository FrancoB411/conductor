defmodule Conductor.Features.Conductor491Test do
  # dendral/conductor#491: each finished Command of Conductor is a Fact of its Card at once, and a Fact that the
  # StateKeeper did not read yet is unknown. Before it, Dendral-Platform#863 got a merge-not-run Delay one second after
  # Conductor merged it, conductor#485 showed Review after the move back to Build, and Dendral-Platform#814 showed no
  # column after put_in_draft. The steps drive one Card through the test GitHost (test/support/adapters/git_host/fake.ex),
  # the test Engineer and the Clock, as conductor#53 does, and run each Command through ObanUniqueJob, which logs its
  # result. No step reads the GitHost after a Command, so each Then reads what the Command's result gave.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-491.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [as: 3, clock_fact: 1]
  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  # The times of Dendral-Platform#863: the merge at 17:06:50, one second before the merge budget ran out.
  @merged_at ~U[2026-12-16 17:06:50Z]
  @budget_end ~U[2026-12-16 17:06:51Z]
  # The merge budget before 20 merges exist: 10 minutes after the green CI.
  @green_at DateTime.add(@budget_end, -600)

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()
    Map.put(board, :conn, build_conn())
  end

  # Scenario: A merge that Conductor ran gives no merge-not-run Stop

  defgiven ~r/^a Card in Review with green CI, and its merge budget runs out at 17:06:51\z/,
           _,
           %{card: card} do
    in_review(card, @green_at)
    assert StateKeeperReads.facts(card).pull_request.merged == false
    :ok
  end

  defwhen ~r/^Conductor merges its pull request at 17:06:50, before the GitHost Sensor reads the pull request again\z/,
          _,
          %{card: card} do
    clock_fact(@merged_at)
    head = StateKeeperReads.facts(card).pull_request.head
    run(%{command: :merge_pull_request, card: card, fingerprint: head, head: head})
    assert Fake.merges(card) == 1
    :ok
  end

  defthen ~r/^the StateKeeper holds the pull request as merged\z/, _, %{card: card} do
    # The job queue holds the done merge, which the Stops read at each Clock Fact (conductor#545).
    assert CommandJobs.stops_view(card).done == %{
             merged: StateKeeperReads.facts(card).pull_request.head
           }

    :ok
  end

  defthen ~r/^no merge-not-run Stop starts, and the Owner gets no Delay alert\z/,
          _,
          %{card: card} do
    StopsPass.run(DateTime.add(@budget_end, 1))
    StopsPass.run(DateTime.add(@budget_end, 60))
    assert for(%Stop{cause: "merge-not-run"} = stop <- stops(card), do: stop) == []
    assert jobs(card, "report_delay") == []
    :ok
  end

  # Scenario: A move by Conductor shows in the card query at once

  defgiven ~r/^a Card in Review whose code review failed\z/, _, %{card: card, conn: conn} do
    in_review(card, @green_at)
    assert column(conn, card) == "Review"
    :ok
  end

  defwhen ~r/^Conductor moves the Card back to Build\z/, _, %{card: card} do
    # The failed review is the reason of the move; the move itself is what this Card changes.
    run(%{command: :move_card, card: card, fingerprint: "#{card}:build", column: "Build"})
    assert Fake.moves(card) |> List.last() == "Build"
    :ok
  end

  defthen ~r/^the card query gives the column Build\z/, _, %{card: card, conn: conn} do
    assert column(conn, card) == "Build"
    :ok
  end

  # Scenario: A Card that the TechLead puts in Draft shows its column

  defgiven ~r/^a Card on no column of the Board\z/, _, %{conn: conn} do
    clock_fact(@merged_at)

    # put_in_draft reads the text of the Card (conductor#433), so the step files the Card on the Gitea twin, which can
    # keep a Card on no board.
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card()
    Twin.take_off_board(card)
    assert Twin.column(card) == nil
    # No Sensor read the Card yet, so its column is unknown (conductor#649).
    assert column(conn, card) == "unknown"
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead puts the Card in Draft\z/, _, %{card: card, conn: conn} do
    reply =
      conn
      |> tech_lead()
      |> put_req_header("content-type", "application/json")
      |> post("/api/commands/put_in_draft", Jason.encode!(%{card: card}))

    assert json_response(reply, 202) == %{"kept" => "put_in_draft", "card" => card}
    Oban.drain_queue(queue: :default)
    assert Twin.column(card) == "Draft"
    :ok
  end

  defthen ~r/^the card query gives the column Draft\z/, _, %{card: card, conn: conn} do
    assert column(conn, card) == "Draft"
    :ok
  end

  # Scenario: An unread Build queue starts no Stop

  defgiven ~r/^Conductor starts after a deploy, and no Build queue came yet\z/,
           _,
           %{card: card} do
    # A Card in Build whose Engineer ran, and ended, before the deploy. The StateKeeper starts with no Card
    # (conductor#545), and no Build queue comes before the first Engineers Fact: the Card is unknown as a whole until
    # the Board Sensor reads it (conductor#542).
    drag_into_build(card)
    :ok = FakeAISession.stop(card)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    assert StateKeeperReads.facts(card) == %{}
    :ok
  end

  defwhen ~r/^the first Clock Fact comes\z/, _, _context do
    clock_fact(@merged_at)
    clock_fact(DateTime.add(@merged_at, 60))
    :ok
  end

  defthen ~r/^no Card in Build gets a no-reason Stop\z/, _, %{card: card} do
    assert stops(card) == []
    :ok
  end

  # Scenario: A required-checks Fact of an older commit is unknown

  defgiven ~r/^an Engineer updated the branch of its pull request, and the required-checks Fact still names the old head\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "old-head")
    Fake.set_ci(card, nil)
    reconcile()

    # The update gives a new head with no CI yet; the GitHost Sensor read the pull request, and its last read of the
    # required checks names the old head.
    Fake.open_pull_request(card, "new-head")
    Fake.set_ci(card, nil)
    reconcile()

    :ok =
      StateKeeper.update(%RequiredChecks{
        card: card,
        commit: "old-head",
        required: ["PR QA / test (pull_request)"],
        reported: ["PR QA / test (pull_request)"]
      })

    assert StateKeeperReads.facts(card).pull_request.head == "new-head"
    HookPass.send(card, "Stop", @merged_at, %{"last_assistant_message" => "Updated the branch."})
    :ok
  end

  defwhen ~r/^the Clock Fact comes\z/, _, _context do
    StopsPass.run(DateTime.add(@merged_at, 10))
    StopsPass.run(DateTime.add(@merged_at, 20 * 60))
    :ok
  end

  defthen ~r/^the Card gets no Stop that says "nothing to wait on"\z/, _, %{card: card} do
    assert for(%Stop{cause: "no-reason"} = stop <- stops(card), do: stop) == []
    :ok
  end

  # The Card goes into Review with green CI, and the Clock Fact at `green_at` sees it green, as conductor#94 does.
  defp in_review(card, green_at) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")

    HookPass.send(card, "Stop", DateTime.add(green_at, -60), %{
      "last_assistant_message" => "PR open."
    })

    Fake.ci_passed(card)

    # The code review passed commit-1 in Build, so the Card goes into Review (conductor#630). The walk queues the
    # merge at once; the test cancels it before ObanUniqueJob runs it, so the steps run the merge themselves.
    :ok =
      Fake.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "commit-1", "v1:inputs"))
      )

    :ok = Board.read_all()
    :ok = CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    assert StateKeeperReads.stage(card) == :review
    StopsPass.run(green_at)
  end

  # ObanUniqueJob keeps the Command and runs it, as for each Command that the CommandPicker picks.
  defp run(command) do
    :ok = ObanUniqueJob.enqueue(command, "A test of conductor#491 runs it.")
    Oban.drain_queue(queue: :default)
  end

  # The column of `card` that the TechLead reads through the card query of the API.
  defp column(conn, card) do
    reply = get(tech_lead(conn), "/api/queries/card", %{"card" => card})
    json_response(reply, 200)["column"]
  end

  defp tech_lead(conn), do: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp jobs(card, command), do: CommandJobs.of(card, command)
end
