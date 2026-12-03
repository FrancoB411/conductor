defmodule Conductor.Runtime.StateKeeper.StopRecorderTest do
  @moduledoc """
  A failed write of the `stops` table never crashes the StateKeeper or the Poller pass, and the end of a Stop and the
  start of the next go in one transaction (conductor#53). A SQLite trigger that refuses each new row stands in for a
  busy database.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Clock
  alias Conductor.FakeEngineer
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @t0 ~U[2026-12-01 05:13:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  test "a refused start keeps the open Stop open, logs the error, and the StateKeeper goes on", %{
    card: card
  } do
    drag_into_build(card)
    stop_line(card, @t0, "Done.")
    pass(DateTime.add(@t0, 10))
    assert [%Stop{cause: "no-reason", ended_at: nil}] = Stops.of_card(card)

    Repo.query!("""
    CREATE TRIGGER stops_busy BEFORE INSERT ON stops
    BEGIN SELECT RAISE(ABORT, 'database is busy'); END
    """)

    keeper = Process.whereis(StateKeeper)

    # The Engineer stops again on a question: the no-reason Stop ends, and an owner-decision Stop starts.
    stop_line(card, DateTime.add(@t0, 60), "Which one do you want?")

    log = capture_log(fn -> pass(DateTime.add(@t0, 70)) end)

    assert log =~ "The StateKeeper could not record the Stops of #{card}: database is busy"
    assert Process.whereis(StateKeeper) == keeper
    # The end did not go without the start.
    assert [%Stop{cause: "no-reason", ended_at: nil}] = Stops.of_card(card)

    Repo.query!("DROP TRIGGER stops_busy")
    pass(DateTime.add(@t0, 80))

    assert [%Stop{cause: "no-reason", ended_by: "engineer"}, %Stop{cause: "owner-decision"}] =
             Stops.of_card(card)
  end

  test "a table that cannot be read logs the error, and the StateKeeper goes on", %{card: card} do
    # The StateKeeper runs for all the tests and deletes the old Stops once a day: a day of no other test makes it try.
    day = ~U[2030-06-15 12:00:00Z]
    drag_into_build(card)
    stop_line(card, day, "Done.")
    Repo.query!("ALTER TABLE stops RENAME TO stops_away")

    log = capture_log(fn -> pass(DateTime.add(day, 10)) end)

    assert log =~ "The StateKeeper could not read the open Stops"
    assert log =~ "The StateKeeper could not delete the old Stops"
    assert :ok = StateKeeper.update(%Clock{now: DateTime.add(day, 20)})
  end

  defp stop_line(card, at, message),
    do:
      FakeEngineer.write_line(
        card,
        Jason.encode!(%{
          "at" => DateTime.to_unix(at),
          "input" => %{"hook_event_name" => "Stop", "last_assistant_message" => message}
        })
      )

  defp pass(now) do
    :ok = Engineers.read_all()
    :ok = StateKeeper.update(%Clock{now: now})
  end
end
