defmodule Conductor.Commands.PutInDraftTest do
  @moduledoc """
  PutInDraft stops its job with the reason when the GitHost refuses the Card for good, and gives any other error so Oban
  tries again (conductor#311). It refuses a Card whose text breaks a rule of the Card spec (conductor#433). The tests
  run the real Gitea Adapter through the Gitea twin.
  """

  # Not async: the tests name the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.PutInDraft
  alias Conductor.Scope
  alias Conductor.Test.CardText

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

  test "One: a Card on no board whose text breaks a rule stops the job with that rule, and stays off the Board" do
    card = off_board(CardText.valid(drop: "Out of Scope"))

    assert PutInDraft.run(Scope.system(), %{card: card}) ==
             {:cancel, "Card spec: no section ### Out of Scope"}

    assert Twin.column(card) == nil
  end

  test "Many: the reason names each broken rule" do
    card = off_board(CardText.valid(drop: "Audit", story: "Feature: F\n"))

    assert PutInDraft.run(Scope.system(), %{card: card}) ==
             {:cancel, "Card spec: no section ### Audit; the Story has no Scenario"}
  end

  test "Zero: a Card whose text breaks no rule goes into Draft, and so does a second request" do
    card = off_board(CardText.valid())

    for _request <- 1..2 do
      assert PutInDraft.run(Scope.system(), %{card: card}) == :ok
      assert Twin.column(card) == "Draft"
    end
  end

  test "Exceptions: a Card that Gitea cannot read gives the error, so Oban tries again" do
    card = off_board(CardText.valid())
    Twin.fail(card, :issue, 500)

    assert {:error, "Gitea answered 500: " <> _body} =
             PutInDraft.run(Scope.system(), %{card: card})

    assert Twin.column(card) == nil
  end

  test "a Card in Build whose text breaks a rule stays in Build" do
    card = Twin.add_card()
    Twin.write_card(card, "No section.")
    Twin.move(card, "Build")

    assert {:cancel, _reason} = PutInDraft.run(Scope.system(), %{card: card})
    assert Twin.column(card) == "Build"
  end

  # A Card on no board with `text`.
  defp off_board(text) do
    card = Twin.add_card()
    Twin.write_card(card, text)
    Twin.take_off_board(card)
    card
  end
end
