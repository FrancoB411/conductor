defmodule Conductor.Features.Conductor171Test do
  # dendral/conductor#171: a merged pull request ends its Card, whoever merged it, whatever its CI result and its
  # column; a closed Card whose session runs gets a Stop; and a start moves a saved merged Card to Done.
  # The steps run the Poller pass (the board reconcile, then the Engineers Sensor) on the test GitHost
  # (test/support/adapters/git_host/fake.ex) and the test Engineer (test/support/fake_ai_session.ex), then run the
  # Commands it picked. One Poller pass stands for the 2 minutes of scenario 1: the Poller reads the Board within them.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and scenario 4 restarts the
  # StateKeeper.
  use Cabbage.Feature, async: false, file: "conductor-171.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [clock_fact: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads

  # Fri 2026-12-04, 10:37 AM EST: the Owner merges the pull request of alton-atland-site#6.
  @t0 ~U[2026-12-04 15:37:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The Owner merges a pull request in Build with no CI result

  defgiven ~r/^a Card in Build whose Engineer runs and whose CI has no result\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.set_ci(card, nil)
    pass()
    assert StateKeeperReads.stage(card) == :build
    assert FakeAISession.running?(card)
    :ok
  end

  defwhen ~r/^the Owner merges the Card's pull request\z/, _, %{card: card} do
    Fake.owner_merges(card)
    pass()
    :ok
  end

  defthen ~r/^Conductor moves the Card to Done within 2 minutes\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :done
    assert List.last(Fake.moves(card)) == "Done"
    assert Fake.merges(card) == 0
    :ok
  end

  defthen ~r/^Conductor ends the Card's Engineer\z/, _, %{card: card} do
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)
    :ok
  end

  # Scenario: The Owner merges a pull request with red CI in Review

  defgiven ~r/^a Card in Review whose CI is red\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)

    # The first pass runs the code review of the green commit in Build, and the next pass finds its Pass and moves the
    # Card to Review (conductor#630): the test Reviewer passes every pull request.
    # The second pass cancels the merge, so the Card stays in Review (conductor#652).
    pass()
    :ok = Board.read_all()
    :ok = Engineers.read_all()
    reconcile_holding_merge(card)
    assert Fake.moves(card) == ["Build", "Review"]

    # The Engineer pushes a commit, and CI fails on it before the Poller reads it.
    Fake.push(card, "bad0001")
    Fake.ci_failed(card)
    :ok
  end

  defthen ~r/^Conductor moves the Card to Done\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :done
    assert List.last(Fake.moves(card)) == "Done"
    :ok
  end

  defthen ~r/^Conductor sends the Engineer no red-CI message\z/, _, %{card: card} do
    assert FakeAISession.prompts() == []
    assert FakeAISession.fresh_starts() == []
    :ok
  end

  # Scenario: A closed Card whose session runs gets a Stop

  defgiven ~r/^a closed Card that is not in Done, whose Engineer has no hooks and still runs\z/,
           _,
           %{card: card} do
    # The Engineer started before the hooks release, so it wrote no state line. A person closes the Card's issue
    # with no merge, and leaves the Card in Build. The pass after the close picks the Stop Command (conductor#464).
    # Since conductor#491 the Stop starts once that Command is done, and the session still runs at the next Clock
    # Fact.
    drag_into_build(card)
    pass()
    Fake.close(card)
    :ok = Board.read_all()
    :ok = Engineers.read_all()

    assert [_stop] =
             Oban.Job |> Repo.all() |> Enum.filter(&(&1.args["command"] == "stop_engineer"))

    clock_fact(DateTime.add(@t0, -1))

    # The job queue holds the done Stop Command, which the Stops read (conductor#545). The Engineers Fact of the next
    # Poller pass comes after it.
    :ok = CommandJobs.done_at(card, "stop_engineer", DateTime.add(@t0, -2))

    assert StateKeeperReads.stage(card) == :build
    assert FakeAISession.running?(card)
    assert [%{hook: nil}] = StateKeeperReads.engineers()
    :ok
  end

  defwhen ~r/^the Clock ticks\z/, _, _context do
    StopsPass.run(@t0)
  end

  defthen ~r/^the Card has an open Stop with the Cause "session-not-ended"\z/,
          _,
          %{card: card} do
    {:ok, stops} = Stops.of_card(card)
    assert [%Stop{cause: "session-not-ended", ended_at: nil}] = stops
    :ok
  end

  # Scenario: A merged Card reaches Done after a restart

  defgiven ~r/^a saved Card in Build whose pull request merged while Conductor was down\z/,
           _,
           %{card: card} do
    # The Owner merged the pull request with no CI result while Conductor was down, and the Board holds the Card in
    # Build. Conductor keeps no saved copy of the Card since conductor#545: its start reads the Card from Gitea.
    Fake.move(card, "Build")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.set_ci(card, nil)
    Fake.owner_merges(card)
    :ok
  end

  defwhen ~r/^Conductor starts\z/, _, _context do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    # The start holds no Card. Its first Poller pass reads the Card, and the first walk of the Card is Done.
    # ObanUniqueJob runs the Commands the pass picked.
    pass()
  end

  # One Poller pass: the board reconcile and the Engineers Sensor, then each Command it picked.
  defp pass do
    :ok = Board.read_all()
    :ok = Engineers.read_all()
    reconcile()
  end

  # The board reconcile, with each merge of `card` cancelled before ObanUniqueJob runs it: the Card stays in Review
  # with no merge (conductor#652).
  defp reconcile_holding_merge(card) do
    :ok = Board.read_all()
    :ok = CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    :ok
  end
end
