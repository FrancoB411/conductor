defmodule Conductor.Runtime.ActionTableTest do
  @moduledoc """
  The StateKeeper keeps a Card's whole Action log while the Card is open, and deletes it 30 days after its newest entry
  once the Card is closed; an entry of a key that is not a Card goes when it is 30 days old
  (lib/conductor/runtime/state_keeper/action_table.ex, conductor#59).
  """

  use Conductor.DataCase, async: true

  alias Conductor.Runtime.StateKeeper.ActionTable

  @now ~U[2026-12-05 12:00:00Z]

  defp write(card, days_ago) do
    entry = %{card: card, command: "show_state", reason: "Showed 'Now: x': y.", result: "done"}
    :ok = ActionTable.write(entry, DateTime.add(@now, -days_ago, :day))
  end

  defp kept(card) do
    {:ok, actions} = ActionTable.of_card(card)
    length(actions)
  end

  test "the daily delete keeps open Cards and young logs, and deletes old logs of closed Cards and old other keys" do
    # An open Card 40 days old: all of it stays.
    write("conductor#1", 40)
    write("conductor#1", 1)

    # A Card closed 29 days ago, whose newest entry is 29 days old: all of it stays, also its older entries.
    write("conductor#2", 45)
    write("conductor#2", 29)
    # A Card closed 31 days ago: all of it goes.
    write("conductor#3", 45)
    write("conductor#3", 31)
    # The roadmap: only its entries older than 30 days go.
    write("roadmap", 31)
    write("roadmap", 29)

    assert ActionTable.delete_old(["conductor#1"], DateTime.add(@now, -30, :day)) == :ok

    assert kept("conductor#1") == 2
    assert kept("conductor#2") == 2
    assert kept("conductor#3") == 0
    assert kept("roadmap") == 1
  end

  test "the log of one Card comes oldest first" do
    for days_ago <- [3, 2, 1], do: write("conductor#4", days_ago)
    {:ok, actions} = ActionTable.of_card("conductor#4")
    assert Enum.map(actions, & &1.at) == Enum.sort_by(Enum.map(actions, & &1.at), & &1, DateTime)
    assert length(actions) == 3
  end
end
