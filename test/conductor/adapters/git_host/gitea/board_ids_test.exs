defmodule Conductor.Adapters.GitHost.Gitea.BoardIdsTest do
  # dendral/conductor#123: the Gitea Adapter keeps the ids of the Board and its columns, and finds the Board again when
  # they are old or when an answer shows that they are wrong. The tests count the requests to the Gitea twin. Not async:
  # the kept ids are one store (Conductor.KeptBoardIds).
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.KeptBoardIds

  setup do
    Twin.new_org()
    KeptBoardIds.keep()
    card = Twin.add_card()
    Twin.move(card, "Build")
    {:ok, %{card: card}}
  end

  test "Zero: with no kept ids, a read finds the Board", %{card: card} do
    assert Gitea.cards_in("Build") == {:ok, [card]}
    assert KeptBoardIds.reads() == [:projects, :columns, {:cards, "22"}]
  end

  test "Many: each kind of read and a move use the kept ids, and see the newest Cards", %{
    card: card
  } do
    assert Gitea.cards_in("Build") == {:ok, [card]}
    Twin.move(card, "Review")
    KeptBoardIds.reads()

    assert Gitea.cards_in("Build") == {:ok, []}
    assert {:ok, [%{card: ^card}]} = Gitea.open_cards_in("Review")
    assert Gitea.column(card) == {:ok, "Review"}
    assert Gitea.move(card, "Done") == :ok
    assert Gitea.column(card) == {:ok, "Done"}

    reads = KeptBoardIds.reads()
    refute :projects in reads or :columns in reads
  end

  test "Boundaries: the ids are kept for less than 10 minutes" do
    assert {:ok, _cards} = Gitea.cards_in("Build")
    KeptBoardIds.age(590)
    KeptBoardIds.reads()
    assert {:ok, _cards} = Gitea.cards_in("Build")
    assert KeptBoardIds.reads() == [{:cards, "22"}]

    KeptBoardIds.age(10)
    assert {:ok, _cards} = Gitea.cards_in("Build")
    assert KeptBoardIds.reads() == [:projects, :columns, {:cards, "22"}]
  end

  describe "with the columns made again after the Adapter kept their ids" do
    setup %{card: card} do
      assert Gitea.column(card) == {:ok, "Build"}
      Twin.renumber_columns(121)
      KeptBoardIds.reads()
      :ok
    end

    test "Exceptions: a move finds the Board again, and moves the Card", %{card: card} do
      assert Gitea.move(card, "Review") == :ok
      assert Twin.column(card) == "Review"
      assert Enum.count(KeptBoardIds.reads(), &(&1 == :projects)) == 1
    end

    test "Exceptions: an add finds the Board again, and adds the Card", %{card: card} do
      Twin.take_off_board(card)
      assert Gitea.add(card, "Draft") == :ok
      assert Twin.column(card) == "Draft"
      assert Enum.count(KeptBoardIds.reads(), &(&1 == :projects)) == 1
    end

    test "Exceptions: the error of the second search is the error of the read" do
      Twin.fail_board(:projects, 500)
      assert {:error, "Gitea answered 500" <> _} = Gitea.cards_in("Build")
      assert KeptBoardIds.reads() == [{:cards, "22"}, :projects]
    end
  end

  test "Exceptions: a 404 on a Board that did not change gives the 404, after one search" do
    assert {:ok, _cards} = Gitea.cards_in("Build")
    KeptBoardIds.reads()
    Twin.fail_board(:column_issues, 404)

    assert {:error, "Gitea answered 404" <> _} = Gitea.cards_in("Build")
    assert KeptBoardIds.reads() == [{:cards, "22"}, :projects, :columns]
  end

  test "Exceptions: another error starts no search" do
    assert {:ok, _cards} = Gitea.cards_in("Build")
    KeptBoardIds.reads()
    Twin.fail_board(:column_issues, 500)

    assert {:error, "Gitea answered 500" <> _} = Gitea.cards_in("Build")
    assert KeptBoardIds.reads() == [{:cards, "22"}]
  end

  # The Owner makes a column after the Adapter kept the ids: no kept id gives 404, and the Board lacks nothing.
  describe "with the column Parking made after the Adapter kept the ids" do
    setup %{card: card} do
      assert Gitea.column(card) == {:ok, "Build"}
      Twin.add_column("Parking")
      Twin.move(card, "Parking")
      KeptBoardIds.reads()
      :ok
    end

    test "Interfaces: the read of the Card gives the new column", %{card: card} do
      assert Gitea.column(card) == {:ok, "Parking"}
      assert Enum.count(KeptBoardIds.reads(), &(&1 == :projects)) == 1
    end

    test "Interfaces: the read of the new column gives its Cards", %{card: card} do
      assert Gitea.cards_in("Parking") == {:ok, [card]}
      assert [:projects, :columns, {:cards, _id}] = KeptBoardIds.reads()
    end

    test "Interfaces: a move takes the Card out of the new column", %{card: card} do
      assert Gitea.move(card, "Build") == :ok
      assert Twin.column(card) == "Build"
    end

    test "Interfaces: an add names the new column of the Card", %{card: card} do
      assert Gitea.add(card, "Draft") == {:error, {:on_board, "Parking"}}
    end
  end

  test "Exceptions: a Card on no column costs one search, and not a second read of the columns",
       %{
         card: card
       } do
    assert Gitea.column(card) == {:ok, "Build"}
    Twin.take_off_board(card)
    KeptBoardIds.reads()

    assert Gitea.column(card) == {:error, :not_in_project}

    assert KeptBoardIds.reads() ==
             [{:cards, "21"}, {:cards, "22"}, {:cards, "23"}, {:cards, "24"}, :projects, :columns]
  end
end
