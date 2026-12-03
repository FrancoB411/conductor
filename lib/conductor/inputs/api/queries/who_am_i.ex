defmodule Conductor.Inputs.API.Queries.WhoAmI do
  @moduledoc """
  The Query "who am I": the Account, the Role and the Card of the Scope that the Authenticator proved. It tests the
  door of the API: each Role sees who Conductor takes it for (conductor#97).
  """

  use Conductor.Query

  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "The Account, Role and Card of `scope`, when the Authorizer allows it."
  @spec run(Scope.t()) :: {:ok, map()} | {:error, :unauthorized}
  def run(%Scope{} = scope) do
    with :ok <- Authorizer.authorize(scope, :who_am_i),
         do: {:ok, %{account: scope.account, role: scope.role, card: scope.card}}
  end
end
