defmodule Conductor.ScopeTest do
  @moduledoc "A Scope holds who acts: the Account and its Role, or the system (lib/conductor/scope.ex)."

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Scope

  test "system/0 has the Role system and no Account" do
    assert %Scope{account: nil, role: :system} = Scope.system()
  end

  test "for_account/2 builds the Scope of the Owner or the TechLead, with no Card" do
    assert %Scope{account: "the-owner", role: :owner, card: nil} =
             Scope.for_account("the-owner", :owner)

    assert %Scope{role: :tech_lead, card: nil} =
             Scope.for_account("dendral-tech-lead", :tech_lead)
  end

  test "for_engineer/1 builds one Account for each Engineer's session, with its Card" do
    assert Scope.for_engineer("conductor#97") ==
             %Scope{account: "card-conductor-97", role: :engineer, card: "conductor#97"}
  end

  test "engineer_name/1 names the Engineer of a Card in lowercase, as a Linux user name must be" do
    assert Scope.engineer_name("conductor#97") == "card-conductor-97"
    assert Scope.engineer_name("Dendral-Platform#716") == "card-dendral-platform-716"
    assert Scope.for_engineer("Dendral-Platform#716").account == "card-dendral-platform-716"
  end

  test "card_of/2 gives the Card of an Engineer name, and nil for any other name" do
    assert Scope.card_of("card-conductor-97", []) == "conductor#97"

    assert Scope.card_of("card-dendral-platform-716", ["conductor#1", "Dendral-Platform#716"]) ==
             "Dendral-Platform#716"

    # With no Card of the Board, the Card is as the name writes it.
    assert Scope.card_of("card-dendral-platform-716", ["Dendral-Platform#71"]) ==
             "dendral-platform#716"

    assert Scope.card_of("card-Dendral-Platform-12", []) == "Dendral-Platform#12"
    assert Scope.card_of("dendral-tech-lead", []) == nil
    assert Scope.card_of("card-conductor", []) == nil
  end

  # conductor#327, `### Rules It Keeps`: one builder and one parser of an Engineer's name, so the name and its Card
  # never drift.
  property "the name of any Card reads back as the same Card" do
    check all(
            repo <- repo(),
            number <- positive_integer(),
            others <- list_of(map({repo(), positive_integer()}, fn {r, n} -> "#{r}##{n}" end))
          ) do
      card = "#{repo}##{number}"

      cards =
        Enum.reject(others, &(Scope.engineer_name(&1) == Scope.engineer_name(card))) ++ [card]

      name = Scope.engineer_name(card)

      assert name == String.downcase(name)
      assert Scope.card_of(name, Enum.shuffle(cards)) == card
      assert Scope.card_of(Scope.for_engineer(card).account, cards) == card

      # With no Board's Cards, the Card as the name writes it builds the same name again: the Adapter keys its own
      # functions with it (`ClaudeCode.Engineers`), and gives no such Card out.
      assert Scope.engineer_name(Scope.card_of(name, [])) == name
    end
  end

  # A repo name of letters, digits and dashes, as Gitea gives it: no dash first, last or twice.
  defp repo do
    [?a..?z, ?A..?Z, ?0..?9]
    |> string(min_length: 1, max_length: 8)
    |> list_of(min_length: 1, max_length: 3)
    |> map(&Enum.join(&1, "-"))
  end
end
