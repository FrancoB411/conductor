defmodule Conductor.Features.Conductor123Test do
  # dendral/conductor#123: Conductor finds the Board once and keeps its ids, through the real Gitea Adapter and the
  # Gitea twin. Not async: the test names the Gitea module as the GitHost Adapter in the app's config, the StateKeeper
  # is a named process, and the kept ids are one store (Conductor.KeptBoardIds).
  use Cabbage.Feature, async: false, file: "conductor-123.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.KeptBoardIds
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
    start_supervised!(Conductor.FakeAISession)
    KeptBoardIds.keep()

    card = Twin.add_card("board-#{System.unique_integer([:positive])}")
    Twin.move(card, "Build")
    :ok = Board.read_all()
    # The first read of the Board finds it, once for both columns.
    assert [:projects, :columns, {:cards, "22"}, {:cards, "23"}] = KeptBoardIds.reads()
    {:ok, %{card: card}}
  end

  # Scenario: The Board is found once

  defgiven ~r/^Conductor read the Board a moment ago\z/, _, _ do
    :ok
  end

  defwhen ~r/^the Board Sensor reads the Board(?: again)?\z/, _, _ do
    :ok = Board.read_all()
    {:ok, %{reads: KeptBoardIds.reads()}}
  end

  defthen ~r/^the Gitea Adapter asks Gitea for the Cards, and not for the projects or the columns\z/,
          _,
          %{reads: reads} do
    assert reads == [{:cards, "22"}, {:cards, "23"}]
  end

  # Scenario: A kept id is gone

  defgiven ~r/^the Owner deleted a column and made it again\z/, _, _ do
    # The twin gives Draft, Build, Review and Done the ids 121 to 124. The Owner moves a Card into the new Build.
    Twin.renumber_columns(121)
    new = Twin.add_card("board-#{System.unique_integer([:positive])}")
    Twin.move(new, "Build")
    {:ok, %{new: new}}
  end

  defwhen ~r/^Gitea answers 404 for the kept id\z/, _, _ do
    :ok = Board.read_all()
    {:ok, %{reads: KeptBoardIds.reads()}}
  end

  defthen ~r/^the Gitea Adapter finds the Board again in the same read\z/, _, %{reads: reads} do
    assert reads == [{:cards, "22"}, :projects, :columns, {:cards, "122"}, {:cards, "123"}]
  end

  defthen ~r/^the read gives the Cards of the new column\z/, _, %{card: card, new: new} do
    assert StateKeeperReads.facts(card).column == "Build"
    assert StateKeeperReads.facts(new).column == "Build"
  end

  # Scenario: The Owner renames a column

  defgiven ~r/^the kept ids are 10 minutes old\z/, _, _ do
    KeptBoardIds.age(600)
    :ok
  end

  defthen ~r/^the Gitea Adapter reads the projects and the columns again\z/, _, %{reads: reads} do
    assert reads == [:projects, :columns, {:cards, "22"}, {:cards, "23"}]
  end
end
