defmodule Conductor.Inputs.API.Queries.Card do
  @moduledoc """
  The Query of one Card: its Board column, as the StateKeeper holds it, and its Stops, the oldest first, each with its
  Cause, its start, its end and who ended it (conductor#94; the read of `StateKeeper.Stops`, which the tests of
  conductor#53 read too). An Engineer reads only its own Card; the policy rule `own_card` of the Authorizer compares
  the Card of its Scope with this Card (conductor#97).
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Scope

  @doc """
  The Card, its column and its Stops, when the Authorizer allows `scope` to read `card`; `{:error, reason}` when the
  StateKeeper cannot read the Stops.
  """
  @spec run(Scope.t(), String.t()) :: {:ok, map()} | {:error, term()}
  def run(%Scope{} = scope, card) do
    with :ok <- Authorizer.authorize(scope, :read_card, card),
         {:ok, stops} <- Stops.of_card(card) do
      {:ok,
       %{
         card: card,
         column: StateKeeper.column(card),
         stops: for(stop <- stops, do: Map.take(stop, [:cause, :began_at, :ended_at, :ended_by]))
       }}
    end
  end
end
