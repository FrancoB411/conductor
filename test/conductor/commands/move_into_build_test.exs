defmodule Conductor.Commands.MoveIntoBuildTest do
  @moduledoc """
  MoveIntoBuild moves a Card into Build through the real Gitea Adapter, stops its job when the Card is on no column of
  the Board, and refuses a Scope that the Authorizer does not allow (conductor#325). It runs the Gitea twin.
  """

  # Not async: the tests name the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.MoveIntoBuild
  alias Conductor.Scope

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok
  end

  test "the system Scope moves a Card in Draft into Build" do
    card = Twin.add_card()

    assert MoveIntoBuild.run(Scope.system(), %{card: card}) == :ok
    assert Twin.column(card) == "Build"
  end

  test "a Card on no column of the Board stops the job, and stays off the Board" do
    card = Twin.add_card()
    Twin.take_off_board(card)

    assert {:cancel, {:not_in_project, _project}} =
             MoveIntoBuild.run(Scope.system(), %{card: card})

    assert Twin.column(card) == nil
  end

  test "an Engineer may not move a Card into Build" do
    card = Twin.add_card()

    assert MoveIntoBuild.run(Scope.for_engineer(card), %{card: card}) ==
             {:error, :unauthorized}

    assert Twin.column(card) == "Draft"
  end
end
