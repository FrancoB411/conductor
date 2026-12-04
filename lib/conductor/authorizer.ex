defmodule Conductor.Authorizer do
  @moduledoc """
  Authorizes each Command and Query (guides/architecture/modules.md, section 8). Any group may call it.

  `authorize/3` takes the `Conductor.Scope` of who acts, the action and, when a rule needs it, the object (such as the
  Card). It asks the LetMe policy `Conductor.Authorizer.Policy` and denies by default: it answers
  `{:error, :unauthorized}` for an action the policy does not name, and for an action no rule allows the Role.

  The Authorizer calls nothing in Conductor but the Scope.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Scope],
    exports: []

  alias Conductor.Authorizer.Policy
  alias Conductor.Scope

  # Each action of the policy, mapped to its LetMe rule name (`:merge_pull_request` to
  # `:conductor_merge_pull_request`). LetMe names a rule `<object>_<action>`, and the callers of the Authorizer name
  # the action alone.
  # shortcut: [sc-571ef839] one LetMe object, so each action name is unique, and the map keys on the action alone;
  # the upgrade path is conductor#72
  @rules Map.new(Policy.list_rules(), &{&1.action, &1.name})

  @doc """
  `:ok` when the policy allows the Role of `scope` to do `action` on `object`, else `{:error, :unauthorized}`.
  An action the policy does not name is refused for every Role.
  """
  @spec authorize(Scope.t(), atom(), term()) :: :ok | {:error, :unauthorized}
  def authorize(%Scope{} = scope, action, object \\ nil) when is_atom(action) do
    case Map.fetch(@rules, action) do
      {:ok, rule} -> Policy.authorize(rule, scope, object)
      :error -> {:error, :unauthorized}
    end
  end
end
