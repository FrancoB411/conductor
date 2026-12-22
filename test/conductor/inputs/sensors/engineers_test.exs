defmodule Conductor.Inputs.Sensors.EngineersTest do
  @moduledoc """
  The Engineers Sensor reads which Engineer sessions run through the test Engineer, and sends one `Engineers` Fact
  (conductor#53). It reads no state of a session: the hooks give it (conductor#121). Before the first read of the Board
  since the start, it sends no Fact (conductor#689).
  """

  # Not async: the StateKeeper and the test Engineer are named processes.
  use Conductor.DataCase, async: false

  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.Engineer
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads

  setup do
    start_supervised!(FakeAISession)
    :ok
  end

  describe "after the first read of the Board" do
    setup do
      :ok = StateKeeper.update(%BuildOrder{order: []})
    end

    test "Zero: with no running Engineer, the Fact names none" do
      :ok = Engineers.read_all()
      assert StateKeeperReads.engineers() == []
    end

    test "Many: each running Engineer has its Card and its session, and no state" do
      cards = for _n <- 1..2, do: "conductor##{System.unique_integer([:positive])}"
      for card <- cards, do: FakeAISession.start(card, "The first prompt.")

      :ok = Engineers.read_all()

      assert Enum.sort(StateKeeperReads.engineers()) ==
               Enum.sort(
                 for card <- cards,
                     do: %Engineer{card: card, session: FakeAISession.session(card)}
               )
    end

    test "an Engineer that stopped is not named" do
      card = "conductor##{System.unique_integer([:positive])}"
      FakeAISession.start(card, "The first prompt.")
      :ok = FakeAISession.stop(card)

      :ok = Engineers.read_all()
      assert StateKeeperReads.engineers() == []
    end

    test "the Fact names the Card of a repo with capitals as the Board names it" do
      card = "Dendral-Platform#679"
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      FakeAISession.start(card, "The first prompt.")

      :ok = Engineers.read_all()

      assert StateKeeperReads.engineers() == [
               %Engineer{card: card, session: "card-dendral-platform-679"}
             ]
    end
  end

  # The rule of conductor#649: a Fact that no Sensor read since the start is unknown.
  test "before the first read of the Board, the Sensor sends no Engineers Fact" do
    FakeAISession.start("Dendral-Platform#679", "The first prompt.")
    # A Clock Fact first: each Engineers Fact then keeps its time in `engineers_at`.
    :ok = StateKeeper.update_time(%Clock{now: ~U[2026-12-21 21:02:00Z]})
    assert StateKeeper.cards() == []

    :ok = Engineers.read_all()

    assert StateKeeperReads.engineers() == []
    assert :sys.get_state(StateKeeper).stops.engineers_at == nil
    refute StateKeeper.board_read?()
  end
end
