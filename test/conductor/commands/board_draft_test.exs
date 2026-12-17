defmodule Conductor.Commands.BoardDraftTest do
  @moduledoc """
  MoveCard puts a Card in no column in Draft with one comment, or gives the error of an add that Gitea refuses. An update of a branch that Gitea answers with an
  error other than a conflict gives that error (conductor#49). Both run the real Gitea Adapter through the Gitea twin.
  """

  # Not async: the tests name the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.MoveCard
  alias Conductor.Commands.UpdateBranch
  alias Conductor.Scope

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok
  end

  test "MoveCard puts a Card in no column in Draft with one comment, and stops" do
    card = Twin.add_card()
    Twin.take_off_board(card)

    assert MoveCard.run(Scope.system(), %{card: card, column: "Review"}) ==
             {:cancel, :not_on_board}

    assert Twin.column(card) == "Draft"
    assert [comment] = Twin.comments(card)
    assert comment =~ "`move_card`"
  end

  test "MoveCard takes no Card of another project: it gives the refusal that names the Board project, and adds nothing" do
    card = Twin.add_card()
    Twin.put_on_other_project(card, "Cards")

    assert MoveCard.run(Scope.system(), %{card: card, column: "Review"}) ==
             {:error, {:not_in_project, "Conductor"}}

    assert Twin.column(card) == nil
    assert Twin.comments(card) == []
  end

  test "MoveCard gives the error of an add that Gitea refuses, so Oban tries again, and writes no comment" do
    card = Twin.add_card()
    Twin.take_off_board(card)
    Twin.fail(card, :add, 500)

    assert {:error, "Gitea answered 500: " <> _body} =
             MoveCard.run(Scope.system(), %{card: card, column: "Review"})

    assert Twin.column(card) == nil
    assert Twin.comments(card) == []
  end

  test "an update that Gitea answers with an error other than a conflict gives the error, so Oban tries again" do
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1")
    Twin.move_master(card)
    # The GitHost sends the update 3 times on a 5xx (conductor#429): each send fails.
    Twin.fail_times(card, :update_pull, 3, 500)

    assert {:error, "Gitea answered 500: " <> _body} =
             UpdateBranch.run(Scope.system(), %{card: card, head: "c0ffee1"})

    assert %{head: "c0ffee1"} = Twin.pull_request(card)
  end
end
