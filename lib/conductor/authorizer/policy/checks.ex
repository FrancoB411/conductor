defmodule Conductor.Authorizer.Policy.Checks do
  @moduledoc "The checks that the rules of `Conductor.Authorizer.Policy` name (LetMe check functions)."

  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope

  @doc "True when the Scope holds `role`."
  @spec role(Scope.t(), term(), Scope.role()) :: boolean()
  def role(%Scope{role: role}, _object, role), do: true
  def role(%Scope{}, _object, _role), do: false

  @doc "True when the Scope is of the Engineer of `card`, the object: an Engineer acts only on its own Card."
  @spec own_card(Scope.t(), term(), true) :: boolean()
  def own_card(%Scope{role: :engineer, card: card}, card, true) when is_binary(card), do: true
  def own_card(%Scope{}, _object, true), do: false

  @doc """
  True when a live grant names the Card of `object` (`%{card: card, granted: cards}`, conductor#325). An ask with no
  Card, such as the list of the tools of a Role, names no Card to move, so it passes; each call names its Card.
  """
  @spec granted_card(Scope.t(), map() | nil, true) :: boolean()
  def granted_card(%Scope{}, %{card: card, granted: granted}, true), do: card in granted
  def granted_card(%Scope{}, nil, true), do: true

  @doc """
  True when a live grant names the one Setting and the one value of `object` (`%{changes: changes, granted: pairs}`,
  conductor#336): `changes` holds one Setting, and `pairs` holds its `{setting, value}`. A save of two Settings names
  no single grant, so it fails. An ask with no save, such as the list of the tools of a Role, passes; each call names
  its Setting.
  """
  @spec granted_setting(Scope.t(), map() | nil, true) :: boolean()
  def granted_setting(%Scope{}, %{changes: changes, granted: granted}, true)
      when map_size(changes) == 1,
      do: hd(Map.to_list(changes)) in granted

  def granted_setting(%Scope{}, %{changes: _changes}, true), do: false
  def granted_setting(%Scope{}, nil, true), do: true

  @doc """
  True when the deny rule `rule` of the tool policy refuses the call of `object` (`%{call: call, lifted: rules}`): the
  rule matches the call, and no live grant lifts it. An ask with no call refuses nothing.
  """
  @spec refused_by(Scope.t(), map(), atom()) :: boolean()
  def refused_by(%Scope{}, %{call: call, lifted: lifted}, rule),
    do: rule not in lifted and ToolPolicy.refuses?(rule, call)

  # An ask with no tool call, such as the question of a Role alone, names no command to refuse.
  def refused_by(%Scope{}, _object, _rule), do: false
end
