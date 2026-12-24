defmodule Conductor.Inputs.API.Queries.Roadmap do
  @moduledoc """
  The Query of the roadmap milestone, for the Progress page (conductor#182). The Owner and the TechLead read it; an
  Engineer may not. It reads the StateKeeper only, and no outside service.

  - `graph/1`: the roadmap graph from the newest `Dependencies` Fact (`StateKeeper.roadmap/0`): the
    milestone with its count, and its open Cards by how many open Cards each waits on, each with its title. Before the
    first Fact, no milestone and no Card, and `read?` is false (conductor#745).
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The milestone and its open Cards in three groups, `ready`, `one` and `more`, when the Authorizer allows `scope` to
  read them; `{:error, reason}` when the StateKeeper does not answer.
  """
  @spec graph(Scope.t()) :: {:ok, map()} | {:error, term()}
  def graph(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_roadmap, :roadmap),
         do: StateKeeper.roadmap()
  end
end
