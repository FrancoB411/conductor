defmodule Conductor.Runtime.EngineerQueueTest do
  @moduledoc """
  The Build queue of the StateKeeper (conductor#203; lib/conductor/runtime/state_keeper/engineer_queue.ex): what counts
  as a running Engineer, and what a failed read does. The scenarios of card 203 cover the turns themselves.
  """

  # Not async: the StateKeeper is one named process.
  use Conductor.DataCase, async: false

  alias Conductor.Core.Facts.Engineers
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper

  doctest Conductor.Runtime.StateKeeper.EngineerQueue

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

  test "a pass whose read fails publishes no Build queue, and starts no Engineer" do
    # The sandbox rolls the drop back when the test ends.
    Repo.query!("DROP TABLE settings")

    ExUnit.CaptureLog.capture_log(fn ->
      :ok = StateKeeper.update(%Engineers{engineers: []})
    end)

    refute_received {:event, %{waiting: _waiting}}
  end
end
