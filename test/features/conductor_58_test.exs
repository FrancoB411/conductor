defmodule Conductor.Features.Conductor58Test do
  # dendral/conductor#58: when a Card gets to Done, or the Owner takes it off the Board, Conductor ends its Engineer.
  # Scenarios 1, 3, 4 and 5 run the Poller pass (the board reconcile, then the Engineers Sensor) on the test GitHost
  # (test/support/adapters/git_host/fake.ex) and the test Engineer (test/support/fake_ai_session.ex), then run the
  # Commands it picked. Scenario 2 runs the real Claude Code Engineer on its stand-ins
  # (test/support/claude_code_test_setup.ex): the stand-in tmux quits Claude Code on "/exit" when FAKE_TMUX_QUITS is
  # set. No script reads the Sidebar: the 2 minutes of scenario 1 are the TechLead's `ListAgents` check after the
  # first merge (the Card's Success Criteria).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, ObanUniqueJob writes to
  # the shared sandbox, and scenario 2 names the Engineer in the app's config and changes the PATH of the whole VM.
  use Cabbage.Feature, async: false, file: "conductor-58.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.StopEngineer
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope
  alias Conductor.StateKeeperReads

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)

    if tags[:claude_code] do
      {:ok, TestSetup.setup(tmp)}
    else
      start_supervised!(FakeAISession)
      card = "conductor##{System.unique_integer([:positive])}"
      Fake.add_card(card)
      {:ok, %{card: card}}
    end
  end

  # Scenario: Conductor ends the Engineer when its Card gets to Done

  defgiven ~r/^a Card in Review whose Engineer runs\z/, _, %{card: card} do
    in_review(card)
    :ok
  end

  defwhen ~r/^Conductor merges the pull request of the Card\z/, _, %{card: card} do
    pass()
    pass()
    assert Fake.merges(card) == 1
    :ok
  end

  defthen ~r/^Conductor ends the Engineer, and the Owner no longer sees it in the Sidebar within 2 minutes\z/,
          _,
          %{card: card} do
    assert StateKeeperReads.stage(card) == :done
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)
    assert FakeAISession.engineers() == []
    :ok
  end

  # Scenario: Conductor ends the Engineer the way a person does

  defgiven ~r/^a Card in Done whose Engineer runs\z/, _, %{card: card} = ctx do
    if Map.has_key?(ctx, :tmux_log) do
      :ok = ClaudeCode.start(card, "the first prompt")
      assert ClaudeCode.running?(card)
    else
      in_done(card)
    end

    :ok
  end

  defwhen ~r/^Conductor ends the Engineer\z/, _, %{card: card} = ctx do
    # First a Claude Code that quits on "/exit"; then, for a second Card, one that does not quit in time.
    System.put_env("FAKE_TMUX_QUITS", "1")
    :ok = StopEngineer.run(Scope.system(), %{card: card})
    System.delete_env("FAKE_TMUX_QUITS")
    quits = File.read!(ctx.tmux_log)

    # The Stop Command removes the Building label of the Card (conductor#83), so the test GitHost holds the Card.
    stuck = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(stuck)
    :ok = ClaudeCode.start(stuck, "the first prompt")
    File.write!(ctx.tmux_log, "")
    :ok = StopEngineer.run(Scope.system(), %{card: stuck})

    {:ok, %{quits: quits, stuck: stuck, stuck_log: File.read!(ctx.tmux_log)}}
  end

  defthen ~r/^Conductor types "\/exit" into the Engineer's session first, and ends the tmux session only when Claude Code does not quit in time\z/,
          _,
          %{card: card, quits: quits, stuck: stuck, stuck_log: stuck_log} do
    session = "card-" <> String.replace(card, "#", "-")
    stuck_session = "card-" <> String.replace(stuck, "#", "-")

    assert quits =~ "send-keys -t =#{session}: -l /exit\nsend-keys -t =#{session}: Enter\n"
    refute quits =~ "kill-session"
    refute ClaudeCode.running?(card)

    # The kill comes after "/exit" and Enter, never before.
    assert [_before, after_exit] =
             String.split(stuck_log, "send-keys -t =#{stuck_session}: Enter\n", parts: 2)

    assert stuck_log =~ "send-keys -t =#{stuck_session}: -l /exit\n"
    assert after_exit =~ "kill-session -t =#{stuck_session}"
    refute ClaudeCode.running?(stuck)
    :ok
  end

  # Scenario: A restart of Conductor does not leave an Engineer behind

  defwhen ~r/^the Owner restarts Conductor before Conductor ends the Engineer\z/, _, %{card: card} do
    # The Stop Command waits in ObanUniqueJob, which keeps it in SQLite; the restart ends the StateKeeper.
    assert [_stop] = stop_jobs(card)
    assert FakeAISession.stops() == []
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  defthen ~r/^Conductor ends the Engineer after the restart\z/, _, %{card: card} do
    pass()
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)
    :ok
  end

  # Scenario: Conductor ends each Engineer once

  defgiven ~r/^a Card in Done whose Engineer Conductor ended\z/, _, %{card: card} do
    in_done(card)
    Oban.drain_queue(queue: :default)
    assert FakeAISession.stops() == [card]
    :ok
  end

  defwhen ~r/^the StateKeeper publishes another Event of the Card\z/, _, %{card: card} do
    :ok = EventBus.publish(%CardChanged{card: card, stage: :done, column: "Done"})
    :ok = EventBus.publish(%WorkEnded{card: card, why: :done, engineer?: true})
    pass()
    :ok
  end

  defthen ~r/^Conductor runs no second Stop Command, and starts no Engineer for the Card\z/,
          _,
          %{card: card} do
    assert FakeAISession.stops() == [card]
    assert FakeAISession.starts() == [card]

    # The pass deleted the Stop job that ran (conductor#196) before it ran the Commands. So a second Stop Command
    # would stay here, as a job that ran after the delete.
    assert stop_jobs(card) == []
    :ok
  end

  # Scenario: A Card that the Owner takes off the Board ends its work

  defgiven ~r/^a Card in Build or Review whose Engineer runs\z/, _, %{card: card} do
    drag_into_build(card)
    pass()
    assert FakeAISession.running?(card)

    # CI fails on the pull request: the prompt of a red CI waits in ObanUniqueJob, not run yet.
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)
    :ok = Board.read_all()
    assert [%Oban.Job{state: "available"}] = jobs(card, "tell_engineer")
    :ok
  end

  defwhen ~r/^the Owner takes the Card off the Board\z/, _, %{card: card} do
    Fake.move(card, nil)
    pass()
    :ok
  end

  defthen ~r/^Conductor ends the Engineer, the same way as for a Card in Done\z/,
          _,
          %{card: card} do
    assert StateKeeperReads.facts(card).column == nil
    assert StateKeeper.cards_in(["Build", "Review"]) |> Enum.member?(card) == false
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)
    :ok
  end

  defthen ~r/^Conductor cancels the queued Commands of the Card, so no Command runs for it\z/,
          _,
          %{card: card} do
    assert [%Oban.Job{state: "cancelled"}] = jobs(card, "tell_engineer")
    assert FakeAISession.prompts() == []
    :ok
  end

  # A Card in Review whose Engineer runs: the Owner's drag into Build starts it, its code review passes, and its green
  # pull request moves the Card to Review. The Owner's move approved the Card, so Conductor merges it.
  defp in_review(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    :ok = Board.read_all()
    :ok = Engineers.read_all()

    # The code review of the green commit runs in Build, and the next read finds its Pass, so the Card shows in Review
    # and the merge waits in ObanUniqueJob (conductor#165, conductor#630): the test Reviewer passes every pull request.
    Oban.drain_queue(queue: :default)
    :ok = Board.read_all()
    assert StateKeeperReads.stage(card) == :review
    assert FakeAISession.running?(card)
  end

  # A Card in Done whose Engineer runs: the merge ran, and the Stop Command waits in ObanUniqueJob.
  defp in_done(card) do
    in_review(card)
    Oban.drain_queue(queue: :default)
    assert Fake.merges(card) == 1
    :ok = Board.read_all()
    assert StateKeeperReads.stage(card) == :done
    assert FakeAISession.running?(card)
  end

  # One Poller pass: the board reconcile and the Engineers Sensor, then each Command it picked.
  defp pass do
    :ok = Board.read_all()
    :ok = Engineers.read_all()
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp stop_jobs(card), do: jobs(card, "stop_engineer")

  defp jobs(card, command),
    do:
      for(
        %Oban.Job{args: %{"command" => ^command, "card" => ^card}} = job <- Repo.all(Oban.Job),
        do: job
      )
end
