defmodule Conductor.Inputs.API.OfferTest do
  # conductor#447: the TechLead's offer of a move lasts until the Owner's next line, so an old offer never turns a later
  # "yes" into a grant. A line that Conductor or the TechLead typed is not the Owner's, so it leaves the offer open.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Inputs.API.GrantRoute
  alias Conductor.Inputs.API.Grants
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Conductor.Test.APIRequests.clock_fact()
    _old = StateKeeper.take_offer()
    :ok
  end

  defp card, do: "conductor##{System.unique_integer([:positive])}"
  defp say(line), do: Grants.record(Grants.owner(), line, "tech lead chat")

  test "the Owner's next line ends the offer, so a later yes grants nothing" do
    :ok = StateKeeper.offer([card()], StateKeeper.now())

    assert {:error, _why} = say("let me think")
    assert StateKeeper.take_offer() == nil
    assert {:error, why} = say("yes")
    assert why =~ "no move is offered"
  end

  test "a yes takes the offer: a second yes grants nothing" do
    offered = card()
    :ok = StateKeeper.offer([offered], StateKeeper.now())

    assert {:granted, [%{card: ^offered}]} = say("yes")
    assert {:error, _why} = say("yes")
  end

  test "a new offer replaces the open one" do
    {old, new} = {card(), card()}
    :ok = StateKeeper.offer([old], StateKeeper.now())
    :ok = StateKeeper.offer([new], StateKeeper.now())

    assert {:granted, [%{card: ^new}]} = say("go")
  end

  test "a line that Conductor typed leaves the offer open" do
    offered = card()
    :ok = StateKeeper.offer([offered], StateKeeper.now())

    assert {:error, _why} = say("Card conductor#1 waits on you. <!-- from=conductor -->")
    assert {:granted, [%{card: ^offered}]} = say("do it")
  end

  describe "the Command offer_move" do
    test "an Engineer may not offer a move: 403, and no offer opens" do
      engineer = Scope.for_engineer(card())

      assert {403, %{reason: why}} = GrantRoute.run(engineer, "offer_move", %{"cards" => card()})
      assert why =~ "may not offer_move"
      assert StateKeeper.take_offer() == nil
    end

    test "text that names no Card, or no text, gets 422, and no offer opens" do
      tech_lead = Scope.for_account(Scope.tech_lead_account(), :tech_lead)

      for params <- [%{"cards" => "the next one"}, %{"cards" => 446}, %{}] do
        assert {422, %{reason: why}} = GrantRoute.run(tech_lead, "offer_move", params)
        assert why =~ "needs the parameter cards"
      end

      assert StateKeeper.take_offer() == nil
    end
  end
end
