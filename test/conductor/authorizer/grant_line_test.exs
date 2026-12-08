defmodule Conductor.Authorizer.GrantLineTest do
  # conductor#349: the line starts with the grant, and the words after it do not count.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Authorizer.GrantLine

  defp card,
    do:
      gen(
        all(
          repo <- member_of(["conductor", "harness", "app-template"]),
          n <- positive_integer(),
          do: "#{repo}##{n}"
        )
      )

  # A grant of a form that ends at a fixed word, alone on its line.
  defp grant do
    one_of([
      map(card(), &"remove Irreversible from #{&1}"),
      map(card(), &"move #{&1} into Build"),
      map(uniq_list_of(card(), min_length: 2, max_length: 4), fn cards ->
        {last, first} = List.pop_at(cards, -1)
        "move #{Enum.join(first, ", ")} and #{last} into Build"
      end)
    ])
  end

  property "the words after a grant, split from it by a comma, a full stop or a space, do not change the grant" do
    check all(
            grant <- grant(),
            split <- member_of([",", ".", " "]),
            words <- string(:printable)
          ) do
      assert {kind, _fields} = alone = GrantLine.read(grant)
      assert kind in [:grant, :grants]
      assert GrantLine.read(grant <> split <> words) == alone
    end
  end

  test "a grant in the middle of a line grants nothing" do
    assert {:error, _why} = GrantLine.read("do not move conductor#81 into Build")
    assert {:error, _why} = GrantLine.read("please remove Irreversible from conductor#81")
  end

  test "a grant word that runs into more letters names no grant" do
    assert {:error, _why} = GrantLine.read("move conductor#81 into Buildings")
    assert {:error, _why} = GrantLine.read("remove Irreversible from conductor#81x")
  end
end
