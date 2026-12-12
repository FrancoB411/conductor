defmodule Conductor.Inputs.API.OwnQueries do
  @moduledoc """
  The Queries of the API that take no parameter and answer about the caller's own session (`API.QueryRoute`): who it
  is, the TechLead's token, its to-do list, and the share of the workstation of each Engineer (conductor#456). Each
  name has its own clause, which names its Query module, so no text of a request becomes a module or an atom.
  """

  alias Conductor.Inputs.API.Queries
  alias Conductor.Scope

  @doc """
  The result of the Query `name` for `scope`, with the action that a refusal names; `:none` when no Query of this
  module has the name.
  """
  @spec run(Scope.t(), String.t()) :: {{:ok, term()} | {:error, term()}, String.t()} | :none
  def run(scope, "who_am_i"), do: {Queries.WhoAmI.run(scope), "who_am_i"}

  def run(scope, "tech_lead_token"),
    do: {Queries.TechLeadToken.run(scope), "read_tech_lead_token"}

  def run(scope, "to_do"), do: {Queries.ToDo.run(scope), "read_to_do"}

  def run(scope, "workstation_share"),
    do: {Queries.WorkstationShare.run(scope), "read_workstation_share"}

  def run(_scope, _name), do: :none
end
