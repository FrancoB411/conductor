defmodule Conductor.DataCaseWriteLockTest do
  # conductor#456: a test that is not async starts while the connection of the earlier test still holds SQLite's write
  # lock, as the sandbox rolls the earlier connection back a moment after it stops the earlier owner. The setup waits
  # for the lock, so the StateKeeper's first write does not fail with "Database busy".
  # Not async: the StateKeeper is a named process, and the test holds the one write lock.
  use ExUnit.Case, async: false

  alias Conductor.Core.Facts.Column
  alias Conductor.DataCase
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Exqlite.Sqlite3

  # The earlier connection holds the lock this long: past the setup's read, well within the busy_timeout of 10 seconds.
  @held_ms 1_000

  test "the setup of a test that is not async waits for the earlier connection's write lock" do
    holder = hold_write_lock(@held_ms)

    :ok = DataCase.setup_sandbox(%{async: false})

    assert :ok =
             StateKeeper.update(%Column{
               card: "conductor##{System.unique_integer([:positive])}",
               column: "Build"
             })

    assert_receive {:released, ^holder}, @held_ms
  end

  # Another connection to the test database takes the write lock, as the connection of an earlier test holds it until
  # its rollback, and gives it back after `ms`.
  defp hold_write_lock(ms) do
    test = self()

    holder =
      spawn_link(fn ->
        {:ok, db} = Sqlite3.open(Repo.config()[:database])
        :ok = Sqlite3.set_busy_timeout(db, 10_000)
        :ok = Sqlite3.execute(db, "BEGIN IMMEDIATE")
        send(test, {:locked, self()})
        Process.send_after(self(), :release, ms)

        receive do
          :release ->
            :ok = Sqlite3.execute(db, "ROLLBACK")
            :ok = Sqlite3.close(db)
            send(test, {:released, self()})
        end
      end)

    assert_receive {:locked, ^holder}, 10_000
    holder
  end
end
