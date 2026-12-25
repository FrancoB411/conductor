defmodule Conductor.Features.Conductor492Test do
  # dendral/conductor#492: each state of a Card names who it waits on. Before it, conductor#485 got a no-reason
  # Stop after its failed code review and Fresh Start, and a no-reason Stop that overlapped its ci-running Stop;
  # Dendral-Platform#864 showed "waiting on the Owner" while its Engineer waited on its own background test run; and
  # Dendral-Platform#817 kept a guard-refused Stop open after the TechLead's answer. The steps drive one Card through
  # the test GitHost (test/support/adapters/git_host/fake.ex), the test Engineer and the Clock, as conductor#491 does. A
  # Command that Conductor queues stays in Oban's table until a step drains the queue, so a step sees it in flight.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-492.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Ecto.Query, only: [from: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.Card
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.EngineerState
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @endpoint ConductorWeb.Endpoint

  @t0 ~U[2026-12-16 09:00:00Z]
  # The times of the overlap of conductor#485.
  @hook ~U[2026-12-16 09:12:22Z]
  @ci_began ~U[2026-12-16 09:12:26Z]
  @changed ~U[2026-12-16 09:20:05Z]
  @line "- The Engineer installs the npm package `left-pad`."

  # A failed code review with one blocking row and fix tries left (conductor#165).
  @failed_review %{
    rows: [
      %{
        key: "DOD 1",
        result: "Fail",
        quote: "the Card shows",
        where: "lib/conductor/core/stops.ex:1",
        reason: "Fix it.",
        blocks?: true
      }
    ],
    score: {"6", "Fix DOD 1."},
    round: 1,
    blocking: ["DOD 1"],
    verdict: "fail"
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()
    Map.put(board, :conn, build_conn())
  end

  # Scenario: Conductor acts after a failed code review

  defgiven ~r/^a Card in Review whose code review failed\z/, _, %{card: card} do
    in_review(card)
    assert Fake.column(card) == {:ok, "Review"}

    # The Reviewer writes its failed review of the newest commit on the Card, as Conductor's code review does.
    :ok =
      Fake.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@failed_review, "commit-1", "v1:inputs"))
      )

    :ok
  end

  defwhen ~r/^Conductor moves the Card back to Build and gives its Engineer a Fresh Start\z/,
          _,
          %{card: card} do
    # Conductor reads the failed review: the Card drops back to Build, and Conductor itself queues the Fresh Start.
    # No step runs the Fresh Start yet: it runs for minutes, as it ends the session and starts a new one.
    :ok = Board.read_all()
    assert StateKeeperReads.stage(card) == :build
    assert %{args: %{"review" => "commit-1"}} = job(card, "fresh_start")

    for minutes <- [1, 4, 9], do: StopsPass.run(later(@t0, minutes * 60))
    :ok
  end

  defthen ~r/^the Card shows "Conductor acts" with the Command fresh_start\z/,
          _,
          %{card: card, conn: conn} do
    assert %{acting: %{command: "fresh_start"}} = lane(card)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#{pill(card)}[data-acting]")
    :ok
  end

  defthen ~r/^the Card gets no no-reason Stop\z/, _, %{card: card} do
    assert causes(card) -- ["no-reason"] == causes(card)
    assert open_stop(card) == nil
    :ok
  end

  # Scenario: The Engineer waits on its own background test run

  defgiven ~r/^an Engineer starts its tests with run_in_background true\z/, _, %{card: card} do
    # A Card in Build with no pull request yet: an idle Engineer with no job would wait on the Owner.
    drag_into_build(card)
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=tech-lead -->"})

    HookPass.send(card, "PostToolUse", later(@t0, 30), %{
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "mix test", "run_in_background" => true}
    })

    assert StateKeeperReads.session(card).jobs == 1
    :ok
  end

  defwhen ~r/^the Engineer ends its turn while the tests run\z/, _, %{card: card} do
    task = %{
      "id" => "task-001",
      "type" => "shell",
      "status" => "running",
      "command" => "mix test"
    }

    HookPass.send(card, "Stop", later(@t0, 40), %{
      "last_assistant_message" => "The tests run in the background.",
      "background_tasks" => [task]
    })

    for minutes <- [1, 15, 45], do: StopsPass.run(later(@t0, minutes * 60))
    :ok
  end

  defthen ~r/^the Card shows that the Engineer waits on its background job\z/,
          _,
          %{card: card, conn: conn} do
    # The Card moves: its pill stays "Working", and its lane names the wait.
    assert %{words: "waiting on its background job", job?: true, cause: nil} = lane(card)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, pill(card), "Working")
    :ok
  end

  defthen ~r/^the Card gets no owner-decision Stop and no no-reason Stop\z/, _, %{card: card} do
    assert causes(card) == []
    :ok
  end

  # Scenario: A new Stop never starts before the open Stop ends

  defgiven ~r/^a Card with an open ci-running Stop that began at 09:12:26\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    reconcile()
    HookPass.send(card, "Stop", @hook, %{"last_assistant_message" => "Pushed. CI runs."})

    # The Stop of conductor#485 began 4 seconds after the Engineer's last hook.
    Repo.delete_all(from(stop in Stop, where: stop.card == ^card))
    Repo.insert!(%Stop{card: card, cause: "ci-running", began_at: @ci_began})
    :ok
  end

  defwhen ~r/^the Card's state changes at 09:20:05 and the last hook came at 09:12:22\z/,
          _,
          %{card: card} do
    # CI fails at 09:20:05 while Conductor runs a Command, so the ci-running Stop ends (conductor#747); then the
    # Command is done, and no hook came since 09:12:22.
    Fake.ci_failed(card)
    reconcile()
    queue(%{command: :update_branch, card: card, fingerprint: "commit-1", head: "commit-1"})
    StopsPass.run(@changed)
    assert [%Stop{cause: "ci-running", ended_at: @changed}] = all_stops(card)

    Repo.update_all(Oban.Job, set: [state: "completed"])
    StopsPass.run(later(@changed, 10 * 60))
    :ok
  end

  defthen ~r/^the new Stop begins at 09:20:05 or later\z/, _, %{card: card} do
    assert [%Stop{ended_at: ended}, %Stop{began_at: began}] = all_stops(card)
    assert DateTime.compare(began, @changed) != :lt
    assert DateTime.compare(began, ended) != :lt
    :ok
  end

  # Scenario: The TechLead's answer ends a refusal

  defgiven ~r/^a Card with an open guard-refused Stop\z/, _, %{card: card} do
    drag_into_build(card)

    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: CardText.valid(put: %{"Implementation Plan" => @line}),
        state: "open"
      })

    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=tech-lead -->"})

    HookPass.send(card, "PermissionDenied", later(@t0, 10), %{
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "npm install left-pad", "description" => "Install left-pad"},
      "reason" => "[Undermining Oversight]"
    })

    StopsPass.run(later(@t0, 20))
    assert %Stop{cause: "guard-refused"} = open_stop(card)
    :ok
  end

  defwhen ~r/^the TechLead answers the Engineer, and the Engineer ends its turn before the next Clock Fact\z/,
          _,
          %{card: card} do
    # Both hooks arrive between two Clock Facts: the StateKeeper stamps each with the time of the last one, 09:01:00.
    StopsPass.run(later(@t0, 60))

    {:ok, _fact} =
      EngineerState.record(card, prompt("Use pad-left instead. <!-- from=tech-lead -->"))

    {:ok, _fact} =
      EngineerState.record(card, %{
        "hook_event_name" => "Stop",
        "last_assistant_message" => "Done with pad-left."
      })

    StopsPass.run(later(@t0, 90))
    :ok
  end

  # Since conductor#512 the answer is a later hook of the Engineer, which moves it past the refusal: the Stop ends at
  # the first Clock Fact after the answer, ended by the Engineer. The Clock sends one each second.
  defthen ~r/^the guard-refused Stop ends at the first Clock Fact after the answer\z/, _, %{
    card: card
  } do
    next_clock_fact = later(@t0, 90)

    assert %Stop{cause: "guard-refused", ended_at: ^next_clock_fact, ended_by: "engineer"} =
             Enum.find(all_stops(card), &(&1.cause == "guard-refused"))

    refute match?(%Stop{cause: "guard-refused"}, open_stop(card))
    :ok
  end

  # Scenario: The status pill reads "Conductor acts" as data

  defgiven ~r/^Conductor runs the Command merge_pull_request on a Card\z/, _, %{card: card} do
    in_review(card)
    queue(%{command: :merge_pull_request, card: card, fingerprint: "commit-1", head: "commit-1"})
    :ok
  end

  defwhen ~r/^the Progress page reads the lanes\z/, _, %{card: card} do
    {:ok, %{lane: lane(card)}}
  end

  defthen ~r/^the lane of the Card holds the field acting with the Command and its start\z/,
          _,
          %{lane: lane, card: card} do
    since = DateTime.truncate(job(card, "merge_pull_request").inserted_at, :second)
    assert lane.acting == %{command: "merge_pull_request", since: since}
    :ok
  end

  # Scenario: The status pill shows the transition

  defgiven ~r/^a Card in Build\z/, _, %{card: card, conn: conn} do
    drag_into_build(card)
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=tech-lead -->"})
    StopsPass.run(later(@t0, 10))
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    refute has_element?(view, "#{pill(card)}[data-acting]")
    assert has_element?(view, pill(card), "Working")
    :ok
  end

  defwhen ~r/^Conductor runs a Command that moves the Card\z/, _, %{card: card} do
    queue(%{command: :move_card, card: card, fingerprint: "#{card}:review", column: "Review"})
    StopsPass.run(later(@t0, 20))
    :ok
  end

  # The browser test of the pill (test/visual/status_pill.spec.mjs, tagged e2e) checks the shape, the pulse and the
  # accent color that `data-acting` gives; here the page sets `data-acting` from the lane, as data.
  defthen ~r/^the status pill of the Card folds to a dot that pulses in the accent colour\z/,
          _,
          %{card: card, conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#{pill(card)}.status-pill[data-acting] .status-pill-dot")
    :ok
  end

  defthen ~r/^the pill stays a dot until the new state arrives\z/, _, %{card: card, conn: conn} do
    StopsPass.run(later(@t0, 5 * 60))
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#{pill(card)}[data-acting]")
    :ok
  end

  defthen ~r/^then the pill extends with the label and the colour of the new state\z/,
          _,
          %{card: card, conn: conn} do
    Oban.drain_queue(queue: :default)
    assert StateKeeperReads.facts(card).column == "Review"
    StopsPass.run(later(@t0, 6 * 60))
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    refute has_element?(view, "#{pill(card)}[data-acting]")
    assert has_element?(view, "#{pill(card)}.text-success .status-pill-label", "Working")
    :ok
  end

  # The Card goes into Review with green CI, and its Engineer ends its turn, as conductor#491 does.
  # The code review runs in Build right after the green CI, and the next reconcile reads its Pass and moves the Card
  # to Review (conductor#630). That reconcile cancels the merge, so no step merges it (conductor#652).
  defp in_review(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    Fake.ci_passed(card)
    reconcile()
    reconcile_holding_merge(card)
    assert StateKeeperReads.stage(card) == :review
    StopsPass.run(later(@t0, 10))
  end

  # ObanUniqueJob keeps the Command, and no step runs it yet: it is in flight.
  defp queue(command),
    do: :ok = ObanUniqueJob.enqueue(command, "A test of conductor#492 runs it.")

  # The one job of `command` of `card` that ObanUniqueJob keeps.
  # The one job of `command` for `card` that the test GitHost did not stop: `in_review/1` holds the merge, so its own
  # merge job ends cancelled (conductor#652).
  defp job(card, command) do
    assert [job] =
             for(
               %{args: %{"card" => ^card, "command" => ^command}, state: state} = job <-
                 Repo.all(Oban.Job),
               state != "cancelled",
               do: job
             )

    job
  end

  # The lane of `card` that the Progress page reads (conductor#182).
  defp lane(card) do
    assert {:ok, %{lanes: [_ | _] = lanes}} = StateKeeper.lanes()
    assert [lane] = for(%{card: ^card} = lane <- lanes, do: lane)
    lane
  end

  # The pill of the Card's Lane strip on the Progress page.
  defp pill(card), do: "#lanes-stack-" <> String.replace(card, "#", "-") <> "-pill"

  defp prompt(text), do: %{"hook_event_name" => "UserPromptSubmit", "prompt" => text}

  defp all_stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp causes(card), do: for(stop <- all_stops(card), do: stop.cause)
  defp open_stop(card), do: Enum.find(all_stops(card), &(&1.ended_at == nil))

  defp later(time, seconds), do: DateTime.add(time, seconds)

  # The board reconcile, with each merge of `card` cancelled before ObanUniqueJob runs it: the Card stays in Review
  # with no merge (conductor#652).
  defp reconcile_holding_merge(card) do
    :ok = Board.read_all()
    :ok = CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    :ok
  end
end
