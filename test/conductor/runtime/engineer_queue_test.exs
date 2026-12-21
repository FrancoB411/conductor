defmodule Conductor.Runtime.EngineerQueueTest do
  @moduledoc """
  The Build queue of the StateKeeper (conductor#203; lib/conductor/runtime/state_keeper/engineer_queue.ex): what counts
  as a running Engineer, and what a failed read does. The scenarios of card 203 cover the turns themselves.
  """

  # Not async: the StateKeeper is one named process.
  use Conductor.DataCase, async: false

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.EngineerQueue
  alias Conductor.Runtime.StateKeeper.SettingTable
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

    capture_log(fn ->
      :ok = StateKeeper.update(%Engineers{engineers: []})
    end)

    refute_received {:event, %{waiting: _waiting}}
  end

  # conductor#672: the Engineer limit bounds every start, also a restart of a Card whose Engineer does not run.
  describe "room/3, the room for a restart under the Engineer limit" do
    setup do
      :ok = SettingTable.save(%{"max_running_cards" => 2}, nil)
      [a, b, card] = for _n <- 1..3, do: "conductor##{System.unique_integer([:positive])}"
      %{a: a, b: b, card: card}
    end

    test "Zero: with no running Engineer, a restart has room", %{card: card} do
      assert EngineerQueue.room(seen([]), [], card) == :ok
    end

    test "One: with one Engineer under a limit of 2, a restart has room", %{a: a, card: card} do
      assert EngineerQueue.room(seen([a]), [card], card) == :ok
    end

    test "Boundaries: at the limit, a restart of a Card whose Engineer does not run gets the limit and its place",
         %{a: a, b: b, card: card} do
      assert EngineerQueue.room(seen([a, b]), [b, card], card) == {:full, 2, 2}
      assert EngineerQueue.room(seen([a, b]), [card], card) == {:full, 2, 1}
    end

    test "Boundaries: at the limit, a Card that waits in no Build queue gets no place", %{
      a: a,
      b: b,
      card: card
    } do
      assert EngineerQueue.room(seen([a, b]), [], card) == {:full, 2, nil}
    end

    test "Boundaries: at the limit, a restart of a running Engineer has room: it ends one session and starts one",
         %{a: a, b: b} do
      assert EngineerQueue.room(seen([a, b]), [], a) == :ok
    end

    test "Boundaries: a kept start that the newest Engineers Fact did not see counts as running",
         %{a: a, b: b, card: card} do
      :ok =
        ObanUniqueJob.enqueue(
          %{command: :start_engineer, card: b, fingerprint: "#{b}:start_engineer"},
          "A test enqueues it."
        )

      assert EngineerQueue.room(%{running: [a], starts: MapSet.new()}, [card], card) ==
               {:full, 2, 1}
    end

    test "Exceptions: a failed read of the Settings gives :error", %{card: card} do
      # The sandbox rolls the drop back when the test ends.
      Repo.query!("DROP TABLE settings")

      assert capture_log(fn ->
               assert EngineerQueue.room(seen([]), [card], card) == :error
             end) =~ "could not read the Settings"
    end

    test "Exceptions: a failed read of the starts of the Engineers gives :error", %{card: card} do
      Repo.query!("DROP TABLE oban_jobs")

      assert capture_log(fn ->
               assert EngineerQueue.room(seen([]), [card], card) == :error
             end) =~ "could not read the starts of the Engineers"
    end
  end

  # What the newest `Engineers` Fact saw: the Engineers of `running`, and each kept start.
  defp seen(running), do: %{running: running, starts: :all}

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
