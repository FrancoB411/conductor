defmodule Conductor.Inputs.API.Queries.RefactorList do
  @moduledoc """
  The Query of the TechLead's weekly refactor list (conductor#210; `Conductor.Core.RefactorList`): the week, and the
  code that the code review scored lowest in it, the lowest Score first, each with its Card, commit, round, reason and
  the files of its pull request. The TechLead proposes refactor Cards from it. The StateKeeper gives the newest saved
  list; before the first weekly pass the week is nil and the list is empty.
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope

  @doc """
  The newest refactor list, when the Authorizer allows `scope` to read it; `{:error, reason}` when the StateKeeper
  cannot read it.
  """
  @spec run(Scope.t()) :: {:ok, map()} | {:error, term()}
  def run(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_refactor_list, :refactor_list),
         do: StateKeeper.refactor_list()
  end
end
