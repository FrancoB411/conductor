defmodule Conductor.Authorizer.RuleNames do
  @moduledoc """
  Maps each action of the LetMe policy to its rule name (`:merge_pull_request` to `:conductor_merge_pull_request`), for
  `Conductor.Authorizer` at its compile (conductor#126). LetMe names a rule `<object>_<action>`, and the callers of the
  Authorizer name the action alone, so each action name must be unique across the objects of the policy. A second rule
  with the same action fails the compile, and the error names the action and both rules.
  """

  @doc "Each action of `rules` (LetMe's `list_rules/0`) with its rule name; raises on an action that two rules name."
  @spec by_action([%{action: atom(), name: atom()}]) :: %{atom() => atom()}
  def by_action(rules) do
    Enum.reduce(rules, %{}, fn %{action: action, name: name}, by_action ->
      case by_action do
        %{^action => other} ->
          raise CompileError,
            description:
              "the policy names the action #{inspect(action)} in two rules, #{inspect(other)} and " <>
                "#{inspect(name)}: the Authorizer keys each rule by its action, so give one of them another name"

        _none ->
          Map.put(by_action, action, name)
      end
    end)
  end
end
