defmodule Conductor.Adapters.GitHost.Gitea.AddTest do
  # dendral/conductor#77: the Gitea module adds a Card to a column that it finds by its title, so the add still works
  # when the column ids change. The Gitea twin gives the Board of the test org new column ids; the real Board's ids
  # are 21 to 24. Each test has its own test org, so the tests are async.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  setup do
    Twin.new_org()
    Twin.renumber_columns(121)
    card = Twin.add_card()
    Twin.take_off_board(card)
    {:ok, %{card: card}}
  end

  test "adds a Card in no column to the column of that title, with new column ids", %{card: card} do
    assert Gitea.add(card, "Draft") == :ok
    assert Twin.column(card) == "Draft"
  end

  test "adds a Card to a column other than the first", %{card: card} do
    assert Gitea.add(card, "Review") == :ok
    assert Twin.column(card) == "Review"
  end

  test "a failed read of a column's issues is the error of the add, and the add sends no add", %{
    card: card
  } do
    Twin.fail_board(:column_issues, 500)

    assert {:error, "Gitea answered 500: " <> message} = Gitea.add(card, "Draft")
    assert message =~ "failed on demand: GET /api/v1/orgs/dendral/projects/5/columns/121/issues"
    assert Twin.column(card) == nil
  end

  test "a column the Board does not have is an error that names it", %{card: card} do
    assert Gitea.add(card, "Ready") == {:error, {:no_column, "Ready"}}
    assert Twin.column(card) == nil
  end
end
