defmodule Conductor.Commands.PutInDraftTest do
  @moduledoc """
  PutInDraft stops its job with the reason when the GitHost refuses the Card for good, and gives any other error so Oban
  tries again (conductor#311). It runs the real Gitea Adapter through the Gitea twin.
  """

  # Not async: the tests name the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.PutInDraft
  alias Conductor.Scope

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok
  end

  test "a Card in another column stops the job with its column, and stays there" do
    card = Twin.add_card()
    Twin.move(card, "Build")

    assert PutInDraft.run(Scope.system(), %{card: card}) == {:cancel, {:on_board, "Build"}}
    assert Twin.column(card) == "Build"
  end

  test "a Card of another project stops the job with that project" do
    card = Twin.add_card()
    Twin.put_on_other_project(card, "Cards")

    assert PutInDraft.run(Scope.system(), %{card: card}) == {:cancel, {:other_project, "Cards"}}
    assert Twin.column(card) == nil
  end

  test "an add that Gitea refuses gives the error, so Oban tries again" do
    card = Twin.add_card()
    Twin.take_off_board(card)
    Twin.fail(card, :add, 500)

    assert {:error, "Gitea answered 500: " <> _body} =
             PutInDraft.run(Scope.system(), %{card: card})

    assert Twin.column(card) == nil
  end
end
