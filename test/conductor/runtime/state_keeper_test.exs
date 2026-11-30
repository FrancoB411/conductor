defmodule Conductor.Runtime.StateKeeperTest do
  @moduledoc """
  The StateKeeper keeps one row of `card_states` for each open Card (dendral/conductor#37): it writes the row when the
  Card's Facts change, and deletes it when the Card reaches Done.
  """

  # Not async: the StateKeeper is a named process, and it writes to the shared sandbox.
  use Conductor.DataCase, async: false

  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.CardState

  setup do
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  test "a change of Facts writes the Card's row", %{card: card} do
    pull_request = %PullRequest{card: card, number: 7, head: "c0ffee1", ci: "success"}
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    :ok = StateKeeper.update(pull_request)

    assert CardState.facts(Repo.get!(CardState, card)) == %{
             column: "Review",
             pull_request: pull_request
           }
  end

  test "a Card that reaches Done loses its row", %{card: card} do
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    assert Repo.get(CardState, card)

    :ok =
      StateKeeper.update(%PullRequest{
        card: card,
        number: 7,
        head: "c0ffee1",
        ci: "success",
        merged: true
      })

    assert StateKeeper.stage(card) == :done
    refute Repo.get(CardState, card)
  end
end
