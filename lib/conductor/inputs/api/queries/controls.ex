defmodule Conductor.Inputs.API.Queries.Controls do
  @moduledoc """
  The Query of what the Controls page shows (conductor#535): the runtime Settings of the Engineer limit, whether the
  Owner saved any, the last move of the limit, the change failure rate of the newest week, and the counts of the Build
  queue of the last pass. The Owner and the TechLead read it; an Engineer may not. The StateKeeper reads it in its own
  process (`StateKeeper.controls/0`), and reads no outside service.
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  What the Controls page shows (`Conductor.Runtime.StateKeeper.Settings.controls/1`), when the Authorizer allows
  `scope` to read it; `{:error, reason}` when the StateKeeper cannot read it or does not answer.
  """
  @spec run(Scope.t()) :: {:ok, map()} | {:error, term()}
  def run(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_controls, :controls),
         do: StateKeeper.controls()
  end
end
