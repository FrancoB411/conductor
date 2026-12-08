defmodule Conductor.Authorizer.GrantLineTest do
  # conductor#349: the line starts with the grant, and the words after it do not count. conductor#336 adds the form
  # "set <setting> to <value>".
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
      map(
        {member_of(["max_running_cards", "max_engineers", "rate_up_below"]), integer(0..100)},
        fn {setting, value} -> "set #{setting} to #{value}" end
      ),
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
            words <- string(:printable),
            # A full stop and a digit after a value of a set line make a decimal, such as "5.3", which the line
            # refuses (the test below).
            not (String.starts_with?(grant, "set ") and split == "." and words =~ ~r/\A\d/)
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

  test "a set line takes a whole number only, also before more words" do
    assert {:grant, %{setting: "max_running_cards", value: 5}} =
             GrantLine.read("set max_running_cards to 5, thanks")

    assert {:error, why} = GrantLine.read("set max_running_cards to 2.5")
    assert why =~ "no whole number"
    assert {:error, why} = GrantLine.read("set max_running_cards to five, thanks")
    assert why =~ "no whole number"
    assert {:error, _why} = GrantLine.read("please set max_running_cards to 5")
  end
end
