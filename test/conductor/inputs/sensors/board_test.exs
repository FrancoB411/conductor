defmodule Conductor.Inputs.Sensors.BoardTest do
  # The Board Sensor's read of a Card that left Build and Review (conductor#98), through the Gitea twin. Not async: the
  # tests name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.KeptBoardIds
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
    start_supervised!(Conductor.FakeAISession)
    # The Gitea Adapter keeps the ids of the Board, as in production (conductor#123).
    KeptBoardIds.keep()

    card = Twin.add_card("board-#{System.unique_integer([:positive])}")
    Twin.move(card, "Build")
    :ok = Board.read_all()
    {:ok, %{card: card}}
  end

  test "One: a Card that the Owner moved from Build to Done gets the Column Fact of Done", %{
    card: card
  } do
    Twin.move(card, "Done")
    :ok = Board.read_all()
    assert StateKeeperReads.facts(card).column == "Done"
  end

  # dendral/conductor#123: "A move of the Owner reaches the StateKeeper at the next tick", with the kept ids of the
  # Board.
  test "Many: each move of the Owner reaches the StateKeeper at the next tick, with one search for the Board",
       %{card: card} do
    for column <- ["Review", "Build", "Draft", "Build", "Done"] do
      Twin.move(card, column)
      :ok = Board.read_all()
      assert StateKeeperReads.facts(card).column == column
    end

    assert Enum.count(KeptBoardIds.reads(), &(&1 == :projects)) == 1
  end

  test "One: a Card that the Owner merged and moved from Review to Done in one tick reaches Done",
       %{card: card} do
    # The Gitea twin fails each merge of Conductor, so the Card waits in Review (conductor#652).
    Twin.fail_times(card, :merge, 10, 500)
    Twin.open_pull_request(card, "c0ffee1", ["lib/conductor.ex"])
    Twin.ci(card, "success")
    reconcile()
    reconcile()
    assert Twin.column(card) == "Review"
    assert StateKeeperReads.stage(card) == :review

    Twin.owner_merges(card)
    Twin.move(card, "Done")
    reconcile()

    assert %{column: "Done", pull_request: %{merged: true}} = StateKeeperReads.facts(card)
    assert StateKeeperReads.stage(card) == :done
  end

  test "Boundaries: a Card that the Owner moved back to Draft as its CI went green is not merged",
       %{card: card} do
    Twin.open_pull_request(card, "c0ffee1", ["lib/conductor.ex"])
    reconcile()

    Twin.ci(card, "success")
    Twin.move(card, "Draft")
    reconcile()

    assert %{merged: false} = Twin.pull_request(card)
    assert StateKeeperReads.facts(card).column == "Draft"
    assert StateKeeperReads.stage(card) == :draft
  end

  test "Boundaries: a webhook read of a Card that the Owner moved back to Draft as its CI went green does not merge it",
       %{card: card} do
    Twin.open_pull_request(card, "c0ffee1", ["lib/conductor.ex"])
    reconcile()

    Twin.ci(card, "success")
    Twin.move(card, "Draft")
    assert :ok = Board.read(card)
    Oban.drain_queue(queue: :default)

    assert %{merged: false} = Twin.pull_request(card)
    assert StateKeeperReads.stage(card) == :draft
  end

  test "Exceptions: a Card that the Owner took off the Board gets a Fact of no column, and the reconcile goes on (conductor#58)",
       %{card: card} do
    Twin.take_off_board(card)
    assert :ok = Board.read_all()
    assert StateKeeperReads.facts(card) |> Map.fetch!(:column) == nil
    refute card in StateKeeper.cards_in(["Build", "Review"])
  end

  # One run of the board reconcile, then ObanUniqueJob runs each Command picked (Oban runs no queue in the tests).
  defp reconcile do
    :ok = Board.read_all()
    Oban.drain_queue(queue: :default)
  end
end
