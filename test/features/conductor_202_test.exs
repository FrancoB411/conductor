defmodule Conductor.Features.Conductor202Test do
  # dendral/conductor#202: the Owner sees the Building label only on a Card whose Engineer runs, because Conductor
  # removes it whenever the Engineer stops.
  # The scenarios run on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex): the Owner drags the Card into Build, and each step runs one Poller pass, then each
  # Command it picked. The test counts the Commands that ran through ObanUniqueJob's jobs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-202.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.ObanUniqueJob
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
    FakeAISession.write_line(card, FakeAISession.state_line("Stop", @t0, %{}))
    pass(later(10))
    assert Fake.labels(card) == ["Building"]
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
    FakeAISession.write_line(card, FakeAISession.state_line("Stop", @t0, %{}))
    pass(later(10))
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
end
