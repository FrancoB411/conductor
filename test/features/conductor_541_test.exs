defmodule Conductor.Features.Conductor541Test do
  # dendral/conductor#541: an empty StateKeeper ended each running Engineer, as a Card that it held no Facts of was
  # "not open". Now Conductor ends such an Engineer only after the Board Sensor reads its Card from Gitea. Each scenario
  # starts an Engineer on the test Engineer (test/support/fake_ai_session.ex) for a Card that the StateKeeper never
  # held, then runs the Sensors on the test GitHost (test/support/adapters/git_host/fake.ex) and the Commands they
  # picked. Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-541.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper

  @now ~U[2026-12-18 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: Conductor starts empty while an Engineer runs

  defgiven ~r/^an Engineer runs on a Card in Build, and the StateKeeper holds no Facts of the Card\z/,
           _,
           %{card: card} do
    unheld_engineer(card, &Fake.move(&1, "Build"))
  end

  defwhen ~r/^the Engineers Sensor sends its Fact before the first Board read\z/, _, _context do
    StopsPass.run(@now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^Conductor picks no stop_engineer Command for the Card, and the Engineer keeps its user and clone\z/,
          _,
          %{card: card} do
    kept(card)

    # The Board read that follows holds the Card in Build, so the next passes keep the Engineer too.
    read_board()
    kept(card)
    :ok
  end

  # Scenario: The Card went to Done while Conductor was down

  defgiven ~r/^an Engineer runs on a Card that the Owner moved into Done, and the StateKeeper holds no Facts of the Card\z/,
           _,
           %{card: card} do
    unheld_engineer(card, &Fake.move(&1, "Done"))
  end

  # Scenario: The Owner took the Card off the Board

  defgiven ~r/^an Engineer runs on a Card that is on no Board, and the StateKeeper holds no Facts of the Card\z/,
           _,
           %{card: card} do
    unheld_engineer(card, &Fake.take_off_board/1)
  end

  # The When and the Thens of the scenarios of Done and off the Board.

  defwhen ~r/^the Board Sensor reads the Card from Gitea\z/, _, %{card: card} do
    # The first Board read reads the Build and Review columns only. Then the Engineers Sensor sends its first Fact
    # (conductor#689), which names the Card: it alone ends no Engineer.
    StopsPass.run(@now)
    read_board()
    assert FakeAISession.stops() == []

    # The next Board read reads the Card of the running Engineer from Gitea.
    read_board()
    assert StateKeeper.cards() |> Enum.member?(card)
    :ok
  end

  defthen ~r/^Conductor ends the Engineer with the reason done\z/, _, %{card: card} do
    ended(card, "the Card is Done")
  end

  defthen ~r/^Conductor ends the Engineer with the reason off_board\z/, _, %{card: card} do
    ended(card, "the Owner took the Card off the Board")
  end

  # Moves `card` on the test GitHost with `move`, and starts its Engineer with no Command of Conductor, so the
  # StateKeeper never holds the Card: as after a start of Conductor with no saved copy (conductor#545).
  defp unheld_engineer(card, move) do
    :ok = move.(card)
    FakeAISession.start(card, "the Engineer's first prompt")
    refute Enum.member?(StateKeeper.cards(), card)
    assert FakeAISession.running?(card)
    :ok
  end

  # The board reconcile, then one more pass of the Engineers Sensor and the Clock, and each Command they picked.
  defp read_board do
    :ok = Board.read_all()
    StopsPass.run(DateTime.add(@now, 60))
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp kept(card) do
    assert FakeAISession.stops() == []
    assert FakeAISession.running?(card)
    {:ok, actions} = StateKeeper.actions_of(card)
    assert for(%{command: "stop_engineer"} = action <- actions, do: action) == []
  end

  defp ended(card, route) do
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)
    {:ok, actions} = StateKeeper.actions_of(card)
    assert [%{reason: reason} | _rest] = for(%{command: "stop_engineer"} = a <- actions, do: a)
    assert reason =~ route
    :ok
  end
end
