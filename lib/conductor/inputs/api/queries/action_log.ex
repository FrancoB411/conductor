defmodule Conductor.Inputs.API.Queries.ActionLog do
  @moduledoc """
  The query of the Action log of one Card (conductor#59): each Command that Conductor ran on the Card, oldest first,
  with its time, its Reason and its result. The Owner and the TechLead read it; an Engineer may not. The StateKeeper
  reads the log in its own process.
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The Card and its Action log, when the Authorizer allows `scope` to read it; `{:error, reason}` when the StateKeeper
  cannot read it.
  """
  @spec run(Scope.t(), String.t()) :: {:ok, map()} | {:error, term()}
  def run(%Scope{} = scope, card) do
    with :ok <- Authorizer.authorize(scope, :read_action_log, card),
         {:ok, actions} <- StateKeeper.actions_of(card) do
      {:ok,
       %{
         card: card,
         actions:
           for(
             action <- actions,
             do: Map.take(action, [:at, :command, :reason, :result])
           )
       }}
    end
  end
end
