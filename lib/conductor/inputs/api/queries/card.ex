defmodule Conductor.Inputs.API.Queries.Card do
  @moduledoc """
  The Query of one Card: its Board column, as the StateKeeper holds it. An Engineer reads only its own Card; the policy
  rule `own_card` of the Authorizer compares the Card of its Scope with this Card (conductor#97).
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc "The Card and its column, when the Authorizer allows `scope` to read `card`."
  @spec run(Scope.t(), String.t()) :: {:ok, map()} | {:error, :unauthorized}
  def run(%Scope{} = scope, card) do
    with :ok <- Authorizer.authorize(scope, :read_card, card),
         do: {:ok, %{card: card, column: StateKeeper.column(card)}}
  end
end
