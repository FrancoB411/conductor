defmodule Conductor.Inputs.API.Queries.ToDo do
  @moduledoc """
  The Query of the to-do list of the caller's Role (conductor#83; `Conductor.Core.ToDo`): the Owner gets first each
  unreachable Sensor (conductor#205) and each capacity signal past its budget (conductor#669), then the Delays; the
  TechLead gets first the last failed Deploy of Conductor (conductor#213) and each capacity signal near its budget, then the Waits under their time budget, each with its time left. The StateKeeper gives the list at
  the time of the last Clock Fact.
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The Role of `scope` and its to-do list, when the Authorizer allows `scope` to read it; `{:error, reason}` when the
  StateKeeper cannot read the Stops.
  """
  @spec run(Scope.t()) :: {:ok, map()} | {:error, term()}
  def run(%Scope{role: role} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_to_do, role),
         {:ok, items} <- StateKeeper.to_do(role),
         do: {:ok, %{role: role, items: items}}
  end
end
