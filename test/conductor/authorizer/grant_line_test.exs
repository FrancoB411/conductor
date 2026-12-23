defmodule Conductor.Authorizer.GrantLineTest do
  # conductor#349: the line starts with the grant, and the words after it do not count. conductor#336 adds the form
  # "set <setting> to <value>". conductor#447 adds "yes" and the short form "build <n>"; conductor#461 reads the offer
  # of "yes" from the last line of the TechLead's last reply.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Authorizer.GrantLine
  alias Conductor.Scope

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
      map(card(), &"merge #{&1}"),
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

  describe "the merge grant (conductor#652)" do
    test "one: merge <repo>#<n> grants the TechLead one approval of that Card's merge" do
      assert GrantLine.read("merge conductor#546") ==
               {:grant,
                %{
                  account: Scope.tech_lead_account(),
                  rule: "approve_merge",
                  card: "conductor#546",
                  count: 1
                }}
    end

    test "interface: case does not count, and a full stop may end the line" do
      for line <- ["MERGE conductor#546", "Merge conductor#546.", "  merge conductor#546  "] do
        assert {:grant, %{rule: "approve_merge", card: "conductor#546"}} = GrantLine.read(line),
               line
      end
    end

    test "many: words after a comma, a full stop or a space do not count" do
      for line <- [
            "merge conductor#546, thanks",
            "merge conductor#546. It is ready",
            "merge conductor#546 now please",
            # The form names one Card: a second Card after a space is words that do not count.
            "merge conductor#546 and conductor#547"
          ] do
        assert {:grant, %{rule: "approve_merge", card: "conductor#546", count: 1}} =
                 GrantLine.read(line),
               line
      end
    end

    test "exceptions: a line with no well-formed Card, or a merge in the middle of a line, grants nothing" do
      for line <- [
            "merge",
            "merge foo",
            "merge 546",
            "merge conductor#",
            "merge #546",
            "merge conductor#546x",
            "please merge conductor#546",
            "do not merge conductor#546",
            "merged conductor#546"
          ] do
        refute match?({:grant, %{rule: "approve_merge"}}, GrantLine.read(line)), line
      end
    end
  end

  describe "the short grants (conductor#447)" do
    @held ["conductor#446", "conductor#447", "Dendral-Platform#759", "Dendral-Platform#447"]

    defp move(card),
      do: %{
        account: Scope.tech_lead_account(),
        rule: "move_into_build",
        card: card,
        count: 1
      }

    test "yes, go and do it grant the one Card that the last line of the reply offers, once" do
      offer = %{
        reply: "I read it.\n\nStart card conductor#446: The milestone is the Epic?\n  \n",
        cards: []
      }

      for line <- ["yes", "Yes.", "go", "GO!", "do it", "Do it."] do
        assert GrantLine.read(line, offer) == {:grants, [move("conductor#446")]}
      end
    end

    test "yes with no reply, or a last line of another form, grants nothing" do
      assert {:error, why} = GrantLine.read("yes", %{reply: nil, cards: @held})
      assert why =~ "no move is offered"
      assert {:error, _why} = GrantLine.read("yes")

      for reply <- [
            "",
            "Start card conductor#446: The milestone is the Epic?\n\nShall I file a follow-up Card?",
            "Start card conductor#446?",
            "Start card 446: The milestone is the Epic?",
            "Start card conductor#446: The milestone is the Epic",
            "**Start card conductor#446: The milestone is the Epic?**",
            "Start card conductor#446 and conductor#447: Two Cards?",
            "Shall I start card conductor#446: The milestone is the Epic?"
          ] do
        assert {:error, _why} = GrantLine.read("yes", %{reply: reply, cards: @held}), reply
      end
    end

    property "yes grants the Card of the offer line that ends any reply" do
      check all(
              card <- card(),
              before <- string(:printable),
              title <- string(:alphanumeric, min_length: 1)
            ) do
        reply = before <> "\nStart card #{card}: #{title}?"
        assert GrantLine.read("yes", %{reply: reply, cards: []}) == {:grants, [move(card)]}
      end
    end

    test "only the fixed words grant an offer: no other word, before or after" do
      offer = %{reply: "Start card conductor#446: The milestone is the Epic?", cards: @held}

      for line <- [
            "yes please",
            "yes, but not 446",
            "sure",
            "ok",
            "let's do card 446",
            "go away",
            "do it later"
          ] do
        assert {:error, _why} = GrantLine.read(line, offer), line
      end
    end

    test "build and start name each Card by <repo>#<n>, or by a bare number that one held Card has" do
      context = %{reply: nil, cards: @held}

      assert GrantLine.read("build 446", context) == {:grants, [move("conductor#446")]}
      assert GrantLine.read("Start 446.", context) == {:grants, [move("conductor#446")]}
      assert GrantLine.read("build 759", context) == {:grants, [move("Dendral-Platform#759")]}

      assert GrantLine.read("build conductor#446 and Dendral-Platform#759", context) ==
               {:grants, [move("conductor#446"), move("Dendral-Platform#759")]}

      assert GrantLine.read("build 446, 759 and 446", context) ==
               {:grants, [move("conductor#446"), move("Dendral-Platform#759")]}

      # A `<repo>#<n>` needs no held Card, as in the long form.
      assert GrantLine.read("build harness#5", context) == {:grants, [move("harness#5")]}
    end

    test "the bare numbers of a line are those of the short form alone (conductor#713)" do
      assert GrantLine.bare_numbers("build 446, conductor#447 and 759.") == ["446", "759"]
      assert GrantLine.bare_numbers("Start 446, then stop at 5") == ["446"]

      for line <- [
            "build conductor#446",
            "build 446 failed again",
            "move conductor#446 into Build",
            "set max_running_cards to 3",
            "yes"
          ] do
        assert GrantLine.bare_numbers(line) == [], line
      end
    end

    test "a bare number of no held Card, or of Cards in two repos, grants nothing and says why" do
      context = %{reply: nil, cards: @held}

      assert {:error, why} = GrantLine.read("build 12", context)
      assert why =~ "no Card #12"

      assert {:error, why} = GrantLine.read("build 446 and 447", context)
      assert why =~ "conductor#447"
      assert why =~ "Dendral-Platform#447"
      assert why =~ "build <repo>#447"
    end

    test "after the Cards of a short form, words count unless a comma or a full stop splits them" do
      context = %{reply: nil, cards: @held}

      assert GrantLine.read("build 446, then stop", context) == {:grants, [move("conductor#446")]}
      assert {:error, _why} = GrantLine.read("build 446 failed again", context)
      assert {:error, _why} = GrantLine.read("the build 446 failed", context)
      assert {:error, _why} = GrantLine.read("build the tests", context)
    end

    test "the long form still grants" do
      assert GrantLine.read("move conductor#446 into Build", %{reply: nil, cards: []}) ==
               {:grants, [move("conductor#446")]}
    end
  end
end
