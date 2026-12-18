defmodule Conductor.Runtime.EngineerQueueTest do
  @moduledoc """
  The Build queue of the StateKeeper (conductor#203; lib/conductor/runtime/state_keeper/engineer_queue.ex): what counts
  as a running Engineer, and what a failed read does. The scenarios of card 203 cover the turns themselves.
  """

  # Not async: the StateKeeper is one named process.
  use Conductor.DataCase, async: false

  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.CardText

  setup do
    Phoenix.PubSub.subscribe(Conductor.PubSub, "events")
    :ok
  end

  test "a start that still waits in ObanUniqueJob counts as a running Engineer, once for its Card" do
    card = "conductor##{System.unique_integer([:positive])}"

    # Two kept starts of one Card, such as the Owner's start and the queue's start: one running Engineer.
    for fingerprint <- ["#{card}:start_engineer", "#{card}:again"] do
      :ok =
        ObanUniqueJob.enqueue(
          %{command: :start_engineer, card: card, fingerprint: fingerprint},
          "A test enqueues it."
        )
    end

    :ok = StateKeeper.update(%Engineers{engineers: []})
    assert_received {:event, %{waiting: waiting, running: 1}}
    refute card in waiting
  end

  # Only the newest BuildOrder Fact sets the Build order (conductor#525): the StateKeeper keeps no copy of the Board
  # order that a Column Fact edits.
  test "a Card that a webhook reads into Build waits for the next board reconcile, then takes its place on the Board" do
    [a, b, c] = for _card <- 1..3, do: "conductor##{System.unique_integer([:positive])}"

    for card <- [a, b], do: into_build(card)
    :ok = StateKeeper.update(%BuildOrder{order: [a, b]})
    flush_queues()

    # The webhook reads C into Build: its walk steps into Build, so the Engineers get their turns at once.
    into_build(c)
    assert_received {:event, %BuildQueue{waiting: waiting}}
    refute c in waiting

    # The next board reconcile names C at its place on the Board.
    :ok = StateKeeper.update(%BuildOrder{order: [a, c, b]})
    assert_received {:event, %BuildQueue{waiting: waiting}}
    assert c in waiting
  end

  test "a pass whose read fails publishes no Build queue, and starts no Engineer" do
    # The sandbox rolls the drop back when the test ends.
    Repo.query!("DROP TABLE settings")

    ExUnit.CaptureLog.capture_log(fn ->
      :ok = StateKeeper.update(%Engineers{engineers: []})
    end)

    refute_received {:event, %{waiting: _waiting}}
  end

  # The Facts of a Card whose valid text the Owner moved into Build, as the Board Sensor reads them.
  defp into_build(card) do
    :ok = StateKeeper.update(%Card{card: card, body: CardText.valid()})
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
  end

  # Drops each Build queue that the earlier Facts published.
  defp flush_queues do
    receive do
      {:event, %BuildQueue{}} -> flush_queues()
    after
      0 -> :ok
    end
  end
end
