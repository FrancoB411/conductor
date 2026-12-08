defmodule Conductor.Inputs.API.Queries.Roadmap do
  @moduledoc """
  The Queries of the roadmap milestone, for the Progress page (conductor#182). The Owner and the TechLead read them;
  an Engineer may not. Both read the StateKeeper only, and no outside service.

  - `graph/1`: the roadmap graph from the newest `Dependencies` Fact (`StateKeeper.roadmap/0`): the
    milestone with its count, and its open Cards by how many open Cards each waits on, each with its title. Before the
    first Fact, no milestone and no Card.
  - `burn_down/1`: the daily burn-down of the milestone (`Conductor.Core.BurnDown`): one row for each of the last 30
    UTC days that Conductor counted, the oldest first, each with its day, `total`, `closed` and `open`.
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

  @doc """
  The saved days of the burn-down, when the Authorizer allows `scope` to read them; `{:error, reason}` when the
  StateKeeper cannot read them.
  """
  @spec burn_down(Scope.t()) :: {:ok, %{days: [map()]}} | {:error, term()}
  def burn_down(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_roadmap, :burn_down),
         {:ok, days} <- StateKeeper.burn_down(),
         do: {:ok, %{days: days}}
  end
end
