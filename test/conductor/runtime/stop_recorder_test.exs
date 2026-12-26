defmodule Conductor.Runtime.StateKeeper.StopRecorderTest do
  @moduledoc """
  A failed write of the `stops` table never crashes the StateKeeper or the Poller pass, and the end of a Stop and the
  start of the next go in one transaction (conductor#53). A SQLite trigger that refuses each new row stands in for a
  busy database. A permission dialog gives an `owner-decision` Stop that the Owner's approval ends.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.MergeBudgetSteps, only: [restart: 0]
  import Conductor.Test.APIRequests, only: [as: 3]
  import Ecto.Query, only: [from: 2]
  import ExUnit.CaptureLog, only: [capture_log: 1]
  import Phoenix.ConnTest, only: [get: 2, json_response: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.StopRecorder
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  @t0 ~U[2026-12-01 05:13:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # conductor#782: the subject of the Owner's email.
  test "an alert of a Delay gets the title of its Card, and each other Event stays" do
    delayed = %StopChanged{card: "conductor#7", stop: 1, change: :delayed}
    shown = %{delayed | change: :shown}
    dependencies = %{board: %{"conductor#7" => %{title: "A page that loads fast"}}}

    assert [%{title: "A page that loads fast"}, ^shown] =
             StopRecorder.titled([delayed, shown], %{}, dependencies)

    # Before the first Dependencies Fact, the title of the Card's pull request, or none.
    cards = %{"conductor#7" => %{facts: %{pull_request: %{title: "A pull request"}}}}
    assert [%{title: "A pull request"}] = StopRecorder.titled([delayed], cards, nil)
    assert [%{title: nil}] = StopRecorder.titled([delayed], %{}, nil)
  end

  test "a refused start keeps the open Stop open, logs the error, and the StateKeeper goes on", %{
    card: card
  } do
    # A pull request whose CI runs: the idle Engineer waits on CI.
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    stop_line(card, @t0, "Done.")
    reconcile()
    StopsPass.run(DateTime.add(@t0, 10))
    assert [%Stop{cause: "ci-running", ended_at: nil}] = stops(card)

    Repo.query!("""
    CREATE TRIGGER stops_busy BEFORE INSERT ON stops
    BEGIN SELECT RAISE(ABORT, 'database is busy'); END
    """)

    keeper = Process.whereis(StateKeeper)

    # CI fails: the ci-running Stop ends, and the next one starts. The words of the Engineer's later turn do not count
    # (conductor#94), so the next one is ci-failed.
    stop_line(card, DateTime.add(@t0, 60), "Which one do you want?")
    Fake.ci_failed(card)
    reconcile()

    log = capture_log(fn -> StopsPass.run(DateTime.add(@t0, 70)) end)

    assert log =~ "The StateKeeper could not record the Stops of #{card}: database is busy"
    assert Process.whereis(StateKeeper) == keeper
    # The end did not go without the start.
    assert [%Stop{cause: "ci-running", ended_at: nil}] = stops(card)

    Repo.query!("DROP TRIGGER stops_busy")
    StopsPass.run(DateTime.add(@t0, 80))

    # CI ends a ci-running Stop, so its end names CI, also after a later turn of the Engineer (conductor#536).
    assert [
             %Stop{cause: "ci-running", ended_by: "ci"},
             %Stop{cause: "ci-failed", text: "Which one do you want?"}
           ] = stops(card)
  end

  test "a permission dialog is an owner-decision Stop, and the tool that runs after the approval ends it by the Owner",
       %{card: card} do
    drag_into_build(card)
    hook_line(card, @t0, %{"hook_event_name" => "UserPromptSubmit", "prompt" => "Go."})
    StopsPass.run(DateTime.add(@t0, 5))
    assert stops(card) == []

    # The Engineer asks for a permission: the Notification hook writes the line.
    hook_line(card, DateTime.add(@t0, 30), %{
      "hook_event_name" => "Notification",
      "notification_type" => "permission_prompt",
      "message" => "Claude needs your permission to use Bash"
    })

    StopsPass.run(DateTime.add(@t0, 40))

    assert [%Stop{cause: "owner-decision", ended_at: nil}] = stops(card)

    # The Owner approves 5 minutes later, and the tool runs: the PostToolUse hook writes the line.
    approved = DateTime.add(@t0, 330)
    hook_line(card, approved, %{"hook_event_name" => "PostToolUse", "tool_name" => "Bash"})
    StopsPass.run(DateTime.add(@t0, 340))

    assert [%Stop{cause: "owner-decision", ended_at: ^approved, ended_by: "owner"}] =
             stops(card)

    # The Engineer works on, and stops at the end of its turn: a new Stop, the asking Stop stays ended. With no pull
    # request, the idle Engineer waits for a person: the TechLead (conductor#121, conductor#650).
    hook_line(card, DateTime.add(@t0, 600), %{
      "hook_event_name" => "Stop",
      "last_assistant_message" => "Done."
    })

    # The Board Poller reads the Card after the idle hook: before that read, the Engineer may have opened a pull
    # request, so the Card waits on no person yet (conductor#542).
    reconcile()
    StopsPass.run(DateTime.add(@t0, 610))

    assert [%Stop{ended_by: "owner"}, %Stop{cause: "tech-lead-decision", ended_at: nil}] =
             stops(card)
  end

  # conductor#492: the lane of a Card holds `acting`, the Command that Conductor queued or runs and its start, so the
  # status pill reads "Conductor acts" as data. A Command that waits for the Engineer's turn to end is no Command in
  # flight, and a Command that ran leaves the lane with no `acting`.
  test "the lane holds the field acting while a Command of its Card is queued or runs", %{
    card: card
  } do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_passed(card)
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    stop_line(card, @t0, "Done.")
    reconcile()
    StopsPass.run(DateTime.add(@t0, 10))
    assert %{acting: nil} = lane(card)

    :ok =
      ObanUniqueJob.enqueue(
        %{command: :merge_pull_request, card: card, fingerprint: "commit-1", head: "commit-1"},
        "A test of conductor#492 runs it."
      )

    queued =
      Repo.one!(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == "merge_pull_request"
        )
      )

    since = DateTime.truncate(queued.inserted_at, :second)
    assert %{acting: %{command: "merge_pull_request", since: ^since}} = lane(card)

    # A report of a Delay moves no Card: it is no Command in flight, so the Delay that it reports stays open.
    :ok =
      ObanUniqueJob.enqueue(
        %{command: :report_delay, card: card, fingerprint: "#{card}:delay:1", text: "A Delay."},
        "A test of conductor#492 runs it."
      )

    assert %{acting: %{command: "merge_pull_request"}} = lane(card)

    # A job that waits for the Engineer's turn (Oban's snooze) is no Command in flight.
    Repo.update_all(from(job in Oban.Job, where: job.id == ^queued.id),
      set: [meta: %{"snoozed" => 1}]
    )

    assert %{acting: nil} = lane(card)

    Repo.update_all(from(job in Oban.Job, where: job.id == ^queued.id), set: [state: "completed"])
    assert %{acting: nil} = lane(card)
  end

  test "a table that cannot be read logs the error, and the StateKeeper goes on", %{card: card} do
    # The StateKeeper runs for all the tests and deletes the old Stops once a day: a day of no other test makes it try.
    day = ~U[2030-06-15 12:00:00Z]
    drag_into_build(card)
    # The pass of the hook runs the day before, so the pass of the day tries the daily delete.
    stop_line(card, DateTime.add(day, -1, :day), "Done.")
    Repo.query!("ALTER TABLE stops RENAME TO stops_away")

    log = capture_log(fn -> StopsPass.run(DateTime.add(day, 10)) end)

    assert log =~ "The StateKeeper could not read the open Stops"
    assert log =~ "The StateKeeper could not delete the old Stops"

    # StopsPass.run/1 waits for the writes: a write after the test's sandbox ends would exit the StateKeeper.
    assert :ok = StopsPass.run(DateTime.add(day, 20))
  end

  test "a failed read of the Stops gives an error and leaves the StateKeeper running", %{
    card: card
  } do
    keeper = Process.whereis(StateKeeper)
    Repo.query!("ALTER TABLE stops RENAME TO stops_away")

    log = capture_log(fn -> assert Stops.of_card(card) == {:error, :read_failed} end)

    assert log =~ "The StateKeeper could not read the Stops of #{card}"
    assert Process.whereis(StateKeeper) == keeper
  end

  # conductor#83: the to-do list reads the time of the last Clock Fact, so before the first one it is empty.
  test "the to-do list of a StateKeeper that has no Clock Fact yet is empty" do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    assert StateKeeper.to_do(:owner) == {:ok, []}
    assert StateKeeper.to_do(:tech_lead) == {:ok, []}
  end

  test "a restart keeps the read key of an unsigned comment until the first BuildOrder Fact (conductor#760)" do
    key = "unsigned-comment c#1/7"

    row = %{
      card: "tech-lead",
      command: "read_to_do",
      reason: "Read.",
      result: "read v1:a\n" <> key
    }

    ActionTable.write(row, @t0)

    :ok = restart()

    StopsPass.run(@t0)
    assert MapSet.to_list(read_keys()) == [key]

    # The Board Sensor read the Board, and no Card holds the comment.
    :ok = StateKeeper.update(%BuildOrder{order: []})
    StopsPass.run(DateTime.add(@t0, 10))
    assert MapSet.to_list(read_keys()) == []
  end

  # conductor#83: a failed read of the open Stops answers 503 to the to-do Query, and names the read.
  test "a failed read of the to-do list answers 503 and leaves the StateKeeper running" do
    StopsPass.run(@t0)
    keeper = Process.whereis(StateKeeper)
    Repo.query!("ALTER TABLE stops RENAME TO stops_away")
    owner = as(Phoenix.ConnTest.build_conn(), LinuxUserHeader.owner(), nil)

    log =
      capture_log(fn ->
        conn = get(owner, "/api/queries/to_do")
        assert %{"error" => "unavailable", "reason" => reason} = json_response(conn, 503)
        assert reason =~ "could not read_to_do"
      end)

    assert log =~ "The StateKeeper could not read the open Stops"
    assert Process.whereis(StateKeeper) == keeper
  end

  test "a StateKeeper that stops before it answers gives an error, not an exit, to the reader", %{
    card: card
  } do
    keeper = Process.whereis(StateKeeper)
    ref = Process.monitor(keeper)

    # The suspended StateKeeper keeps the read in its queue; the trace tells the test when the read is there.
    :ok = :sys.suspend(keeper)
    1 = :erlang.trace(keeper, true, [:receive])
    read = Task.async(fn -> Stops.of_card(card) end)
    assert_receive {:trace, ^keeper, :receive, {:"$gen_call", _from, {:stops_of, ^card}}}

    Process.exit(keeper, :kill)

    assert {:error, {:exit, {:killed, _call}}} = Task.await(read)
    assert_receive {:DOWN, ^ref, :process, ^keeper, :killed}

    # The supervisor of the work (conductor#40) starts a new StateKeeper for the next tests. Its answer comes after
    # the restart, so the new StateKeeper has its name.
    _children = Supervisor.which_children(Conductor.WorkSupervisor)
    assert is_pid(Process.whereis(StateKeeper))
  end

  # The key of each item that the TechLead read, as the StateKeeper keeps it in memory.
  defp read_keys, do: :sys.get_state(StateKeeper).stops.to_do.reads.seen

  defp stop_line(card, at, message),
    do: hook_line(card, at, %{"hook_event_name" => "Stop", "last_assistant_message" => message})

  defp hook_line(card, at, input),
    do: HookPass.send(card, input["hook_event_name"], at, input)

  # The Stops of `card`, from a read that must not fail.
  defp lane(card) do
    {:ok, %{lanes: lanes}} = StateKeeper.lanes()
    Enum.find(lanes, &(&1.card == card))
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  # conductor#491, conductor#545: a Command that is done is a Fact of its Card, and the Stops read it from the job queue
  # at the next Clock Fact, before any Sensor reads the change. A restart keeps it.
  describe "a Command result is a Fact of its Card (conductor#491)" do
    test "a merge that is done gives its merged head, and a green Card gets no merge-not-run", %{
      card: card
    } do
      drag_into_build(card)
      Fake.open_pull_request(card, "commit-1")
      Fake.ci_passed(card)
      reconcile()

      # The code review of the green commit runs in Build, and the next pass reads its Pass (conductor#630).
      reconcile()
      StopsPass.run(@t0)

      merge(card, "commit-1", @t0, "done")
      assert CommandJobs.stops_view(card).done == %{merged: "commit-1"}

      StopsPass.run(DateTime.add(@t0, 11 * 60))
      assert for(%Stop{cause: "merge-not-run"} = stop <- stops(card), do: stop) == []

      # A merge that only updated the branch gives nothing: its result text is not done.
      merge(card, "commit-2", DateTime.add(@t0, 12 * 60), "done: :branch_updated")
      assert CommandJobs.stops_view(card).done == %{merged: "commit-1"}
    end

    test "a stop_engineer that is done asks the session to end, until a later start of a session",
         %{card: card} do
      drag_into_build(card)
      :ok = CommandJobs.done_at(card, "start_engineer", DateTime.add(@t0, -60))
      StopsPass.run(@t0)

      stop(card, "label-only", DateTime.add(@t0, 1), %{label_only: true})
      assert CommandJobs.stops_view(card).done == nil

      asked = DateTime.add(@t0, 2)
      stop(card, "stop-1", asked, %{})
      assert CommandJobs.stops_view(card).done == %{ending: asked}

      # A restart of the Engineer is a new session: the ask is over (conductor#545).
      CommandJobs.completed(
        %{command: :restart_engineer, card: card, fingerprint: "restart-1"},
        DateTime.add(@t0, 40)
      )

      assert CommandJobs.stops_view(card).done == nil

      # The session ends: no Stop says that it did not.
      stop(card, "stop-2", DateTime.add(@t0, 50), %{})
      :ok = FakeAISession.stop(card)
      StopsPass.run(DateTime.add(@t0, 60))
      assert for(%Stop{cause: "session-not-ended"} = stop <- stops(card), do: stop) == []
    end

    defp merge(card, head, at, result),
      do:
        CommandJobs.completed(
          %{command: :merge_pull_request, card: card, fingerprint: head, head: head},
          at,
          result
        )

    defp stop(card, fingerprint, at, more),
      do:
        CommandJobs.completed(
          Map.merge(%{command: :stop_engineer, card: card, fingerprint: fingerprint}, more),
          at
        )
  end

  # conductor#496, conductor#545: the newest done Command that moves each Card comes from the job queue, from which the
  # Stops time a Card that waits on Conductor's next Command.
  describe "the newest Command of a Card (conductor#496)" do
    test "a done Command that moves the Card is its newest Command, and a Command that moves no Card is not",
         %{
           card: card
         } do
      drag_into_build(card)
      :ok = CommandJobs.done_at(card, "start_engineer", DateTime.add(@t0, -60))
      StopsPass.run(@t0)

      CommandJobs.completed(
        %{command: :update_branch, card: card, fingerprint: "commit-1", head: "commit-1"},
        @t0
      )

      assert CommandJobs.stops_view(card).acted == %{command: "update_branch", at: @t0}

      # A report of a Delay moves no Card, so the newest Command stays.
      CommandJobs.completed(
        %{command: :report_delay, card: card, fingerprint: "delay-1"},
        DateTime.add(@t0, 60)
      )

      assert CommandJobs.stops_view(card).acted == %{command: "update_branch", at: @t0}
    end
  end
end
