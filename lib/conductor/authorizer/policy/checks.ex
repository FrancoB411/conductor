defmodule Conductor.Authorizer.Policy.Checks do
  @moduledoc "The checks that the rules of `Conductor.Authorizer.Policy` name (LetMe check functions)."

  alias Conductor.Scope

  @doc "True when the Scope holds `role`."
  @spec role(Scope.t(), term(), Scope.role()) :: boolean()
  def role(%Scope{role: role}, _object, role), do: true
  def role(%Scope{}, _object, _role), do: false
end
