defmodule Conductor.Inputs.PollerPassTest do
  @moduledoc """
  One Poller pass runs the board reconcile, the Engineers Sensor and the Clock Sensor, so the StateKeeper records the
  Stops of each Card from the Facts of that pass (conductor#53).
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeEngineer
  alias Conductor.Inputs.PollerPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads

  # Tue 2026-12-01, 00:13 AM EST: the Engineer ends its turn.
  @at ~U[2026-12-01 05:13:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  test "one pass reads the Board, each state line and the time, and records the Stop", %{
    card: card
  } do
    # The Owner drags the Card into Build, and its Engineer runs: only the pass reads the move.
    Fake.move(card, "Build")
    FakeEngineer.start(card, "The first prompt.")

    line = %{
      "at" => DateTime.to_unix(@at),
      "input" => %{"hook_event_name" => "Stop", "last_assistant_message" => "Done."}
    }

    FakeEngineer.write_line(card, Jason.encode!(line))

    assert PollerPass.run() == :ok

    assert StateKeeperReads.stage(card) == :build

    assert [%Stop{cause: "no-reason", began_at: @at, ended_at: nil}] =
             stops(card)
  end

  # The Stops of `card`, from a read that must not fail.
  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
