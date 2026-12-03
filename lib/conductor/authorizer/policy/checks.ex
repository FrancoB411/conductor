defmodule Conductor.Authorizer.Policy.Checks do
  @moduledoc "The checks that the rules of `Conductor.Authorizer.Policy` name (LetMe check functions)."

  alias Conductor.Scope

  @doc "True when the Scope holds `role`."
  @spec role(Scope.t(), term(), Scope.role()) :: boolean()
  def role(%Scope{role: role}, _object, role), do: true
  def role(%Scope{}, _object, _role), do: false

  @doc "True when the Scope is of the Engineer of `card`, the object: an Engineer acts only on its own Card."
  @spec own_card(Scope.t(), term(), true) :: boolean()
  def own_card(%Scope{role: :engineer, card: card}, card, true) when is_binary(card), do: true
  def own_card(%Scope{}, _object, true), do: false
end
