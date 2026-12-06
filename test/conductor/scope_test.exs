defmodule Conductor.ScopeTest do
  @moduledoc "A Scope holds who acts: the Account and its Role, or the system (lib/conductor/scope.ex)."

  use ExUnit.Case, async: true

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

  test "engineer_card/1 gives the Card of an Engineer Account, and nil for any other Account" do
    assert Scope.engineer_card("card-conductor-97") == "conductor#97"
    assert Scope.engineer_card("card-Dendral-Platform-12") == "Dendral-Platform#12"
    assert Scope.engineer_card(Scope.for_engineer("app-template#3").account) == "app-template#3"
    assert Scope.engineer_card("dendral-tech-lead") == nil
    assert Scope.engineer_card("card-conductor") == nil
  end
end
