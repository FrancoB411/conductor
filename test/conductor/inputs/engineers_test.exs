defmodule Conductor.Inputs.Sensors.EngineersTest do
  @moduledoc """
  The Engineers Sensor reads which Engineer sessions run through the test Engineer, and sends one `Engineers` Fact
  (conductor#53). It reads no state of a session: the hooks give it (conductor#121).
  """

  # Not async: the StateKeeper and the test Engineer are named processes.
  use Conductor.DataCase, async: false

  alias Conductor.Core.Facts.Engineer
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.StateKeeperReads

  setup do
    start_supervised!(FakeAISession)
    :ok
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
               for card <- cards, do: %Engineer{card: card, session: FakeAISession.session(card)}
             )
  end

  test "an Engineer that stopped is not named" do
    card = "conductor##{System.unique_integer([:positive])}"
    FakeAISession.start(card, "The first prompt.")
    :ok = FakeAISession.stop(card)

    :ok = Engineers.read_all()
    assert StateKeeperReads.engineers() == []
  end
end
