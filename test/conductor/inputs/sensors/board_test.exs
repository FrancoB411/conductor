defmodule Conductor.Inputs.Sensors.BoardTest do
  # The Board Sensor's read of a Card that left Build and Review (conductor#98), through the Gitea twin. Not async: the
  # tests name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
    start_supervised!(Conductor.FakeEngineer)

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

  test "Exceptions: a Card that the Owner took off the Board gets no Fact, and the reconcile goes on",
       %{card: card} do
    Twin.take_off_board(card)
    assert :ok = Board.read_all()
    assert StateKeeperReads.facts(card).column == "Build"
  end
end
