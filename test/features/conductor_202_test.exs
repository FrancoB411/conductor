defmodule Conductor.Features.Conductor202Test do
  # dendral/conductor#202: the Owner sees the Building label only on a Card whose Engineer runs, because Conductor
  # removes it whenever the Engineer stops.
  # dendral/conductor#538: the end of an Engineer is a level that each Poller pass reads, not a change that Conductor
  # saw. So the label also leaves a Card whose Engineer ended while Conductor was down, and stays while a start runs.
  # The scenarios run on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex): the Owner drags the Card into Build, and each step runs one Poller pass, then each
  # Command it picked. The test counts the Commands that ran through ObanUniqueJob's jobs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-202.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import Conductor.Test.APIRequests, only: [save_settings: 2]
  import Phoenix.ConnTest, only: [build_conn: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo

  # Sat 2026-12-05, 10:00 AM EST: the Engineer writes its last state line.
  @t0 ~U[2026-12-05 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: An Engineer exits on a Card in Build

  defgiven ~r/^a Card in Build with the Building label\z/, _, %{card: card} do
    drag_into_build(card)
    assert FakeAISession.starts() == [card]
    HookPass.send(card, "Stop", @t0, %{})
    pass(later(10))
    assert Fake.labels(card) == ["Building"]
    limit_full()
    :ok
  end

  defwhen ~r/^its Engineer session ends and the Engineers Sensor reads no running Engineer\z/,
          _,
          %{card: card} do
    :ok = FakeAISession.stop(card)
    pass(later(20))
    :ok
  end

  defthen ~r/^Conductor removes the Building label once\z/, _, %{card: card} do
    assert Fake.labels(card) == []
    pass(later(30))
    pass(later(40))
    assert unlabels(card) == 1
    :ok
  end

  # Scenario: A restarted Engineer gets the label again

  defgiven ~r/^the same Card with no label\z/, _, %{card: card} do
    drag_into_build(card)
    HookPass.send(card, "Stop", @t0, %{})
    pass(later(10))
    limit_full()
    :ok = FakeAISession.stop(card)
    pass(later(20))
    assert Fake.labels(card) == []
    :ok
  end

  # ObanUniqueJob holds the first start of the Card already (`<card>:start_engineer`), so the step runs the start
  # with a new fingerprint, as a later start of the same Card does.
  defwhen ~r/^Conductor starts its Engineer again\z/, _, %{card: card} do
    :ok =
      ObanUniqueJob.enqueue(
        %{command: :start_engineer, card: card, fingerprint: "again"},
        "A test enqueues it."
      )

    Oban.drain_queue(queue: :default)
    pass(later(30))
    :ok
  end

  defthen ~r/^the Card has the Building label\z/, _, %{card: card} do
    assert FakeAISession.running?(card)
    assert Fake.labels(card) == ["Building"]
    assert unlabels(card) == 1
    :ok
  end

  # Scenario: An Engineer ends while Conductor is down (conductor#538)

  defgiven ~r/^a Card in Build with the Building label, and its Engineer ended while Conductor was down\z/,
           _,
           %{card: card} do
    started_with_label(card)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    :ok = FakeAISession.stop(card)
    :ok
  end

  defwhen ~r/^Conductor restarts and the Engineers Sensor reads the sessions\z/, _, %{card: card} do
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    refute FakeAISession.running?(card)
    :ok = EventBus.subscribe()

    # The StateKeeper starts with no Card (conductor#545): the Board Sensor of the first Poller pass reads it.
    :ok = BoardActions.read_column(card)
    pass(later(20))
    :ok
  end

  # The EngineerEnded Event goes to the CommandPicker only: the StateKeeper publishes it again at each pass, so no page
  # gets it (guides/architecture/modules.md, the EventBus).
  defthen ~r/^Conductor removes the Building label of the Card\z/, _, %{card: card} do
    assert Fake.labels(card) == []
    assert unlabels(card) == 1
    refute_received {:event, %{ended: _ended}}
    :ok
  end

  # Scenario: A restart of the Engineer keeps its label (conductor#538)

  # The RestartEngineer Command waits in Oban: it ended the session and has not started the new one yet.
  defgiven ~r/^a Card in Build whose RestartEngineer Command runs\z/, _, %{card: card} do
    started_with_label(card)

    :ok =
      ObanUniqueJob.enqueue(
        %{command: :restart_engineer, card: card, fingerprint: "restart"},
        "A test enqueues it."
      )

    :ok
  end

  # The pass runs no Command, so the RestartEngineer Command stays in flight.
  defwhen ~r/^the Engineers Sensor finds no session of the Card\z/, _, %{card: card} do
    :ok = FakeAISession.stop(card)
    StopsPass.run(later(20))
    :ok
  end

  defthen ~r/^Conductor leaves the Building label on the Card\z/, _, %{card: card} do
    assert removals(card) == 0
    Oban.drain_queue(queue: :default)
    assert Fake.labels(card) == ["Building"]
    :ok
  end

  # Scenario: A running Engineer keeps its label (conductor#538)

  defgiven ~r/^a Card in Build whose Engineer runs\z/, _, %{card: card} do
    started_with_label(card)
    assert FakeAISession.running?(card)
    :ok
  end

  defwhen ~r/^the Engineers Sensor reads the sessions\z/, _, _state do
    pass(later(20))
    :ok
  end

  defthen ~r/^Conductor picks no removal of the Building label\z/, _, %{card: card} do
    assert removals(card) == 0
    assert Fake.labels(card) == ["Building"]
    :ok
  end

  # The Owner drags `card` into Build, its Engineer starts and adds the label, and one pass sees it run.
  defp started_with_label(card) do
    drag_into_build(card)
    HookPass.send(card, "Stop", @t0, %{})
    pass(later(10))
    assert Fake.labels(card) == ["Building"]
    :ok
  end

  # Another Engineer runs, and the Owner saves the Engineer limit 1. So a Card whose Engineer ends waits in the Build
  # queue with no label: Conductor starts it again only when a place is free (conductor#654).
  defp limit_full do
    other = BoardActions.new_card_in_build()
    assert FakeAISession.running?(other)
    _saved = save_settings(build_conn(), %{"max_running_cards" => 1})
    :ok
  end

  # One Poller pass at `now`: the Engineers Sensor and the Clock, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)

  # The Stop Commands of `card` that ran to remove only its label.
  defp unlabels(card),
    do:
      length(
        for %Oban.Job{
              args: %{"command" => "stop_engineer", "card" => ^card, "label_only" => true},
              state: "completed"
            } <- Repo.all(Oban.Job),
            do: :ran
      )

  # The Stop Commands of `card` that Conductor picked to remove only its label, in any state of their jobs.
  defp removals(card),
    do:
      length(
        for %Oban.Job{
              args: %{"command" => "stop_engineer", "card" => ^card, "label_only" => true}
            } <-
              Repo.all(Oban.Job),
            do: :picked
      )
end
