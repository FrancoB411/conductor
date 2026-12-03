defmodule Conductor.Inputs.API.Queries.TechLeadToken do
  @moduledoc """
  The Query of the TechLead token: only the Owner may ask it, and he hands the token to the TechLead's session. The
  running Conductor signs the token with the secret it keeps in memory, so the token holds until Conductor restarts
  (conductor#97).
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Scope
  alias Conductor.Tokens

  @doc "A new TechLead token, when the Authorizer allows `scope` to read it."
  @spec run(Scope.t()) :: {:ok, map()} | {:error, :unauthorized}
  def run(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :read_tech_lead_token),
         do: {:ok, %{token: Tokens.tech_lead()}}
  end
end
