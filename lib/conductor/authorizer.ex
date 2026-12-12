defmodule Conductor.Authorizer do
  @moduledoc """
  Authorizes each Command and Query (guides/architecture/modules.md, section 8). Any group may call it.

  `authorize/3` takes the `Conductor.Scope` of who acts, the action and, when a rule needs it, the object (such as the
  Card). It asks the LetMe policy `Conductor.Authorizer.Policy` and denies by default: it answers
  `{:error, :unauthorized}` for an action the policy does not name, and for an action no rule allows the Role.

  The tool policy (guides/architecture/tool-policy.md, conductor#72) is the action `:run_command`.
  `authorize_command/3` answers for one tool call of a session, and names the deny rule and its `use` line on a refusal.
  `deny_rules/1` gives the rules of a Role for the settings of its AI coding tool, `read_grant/2` reads the Owner's
  grant line into its fields, and `read_offer/1` reads the Cards of the TechLead's offer
  (`Conductor.Authorizer.GrantLine`).

  The Authorizer calls nothing in Conductor but the Scope.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Scope],
    exports: []

  alias Conductor.Authorizer.GrantLine
  alias Conductor.Authorizer.Policy
  alias Conductor.Authorizer.RuleNames
  alias Conductor.Authorizer.ToolCalls
  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope

  # Each action of the policy, mapped to its LetMe rule name (`:merge_pull_request` to
  # `:conductor_merge_pull_request`). LetMe names a rule `<object>_<action>`, and the callers of the Authorizer name
  # the action alone, so a second rule with the same action fails the compile (conductor#126).
  @rules RuleNames.by_action(Policy.list_rules())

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

  @doc """
  The answer of the tool policy for `call`, one tool call of the session of `scope`, when `grants` are the live
  grants of its Account (`Conductor.Authorizer.ToolCalls`): `:ok`, `{:granted, rule}`, `{:refused, rule, use}` or
  `{:error, :unauthorized}`.
  """
  @spec authorize_command(Scope.t(), ToolPolicy.call(), [ToolCalls.grant()]) ::
          :ok | {:granted, atom()} | {:refused, atom(), String.t()} | {:error, :unauthorized}
  defdelegate authorize_command(scope, call, grants), to: ToolCalls

  @doc """
  The deny rules of the tool policy for the sessions of `role`, in order: each with its `id`, `use` line and the
  `settings` patterns of the AI coding tool. A Role that runs no session has none.
  """
  @spec deny_rules(Scope.role()) :: [ToolPolicy.rule()]
  defdelegate deny_rules(role), to: ToolCalls

  @doc """
  The fields of the Owner's grant line `line` (`Conductor.Authorizer.GrantLine`): a grant, a withdraw, or why the line
  is neither. `context` holds the TechLead's open offer and the Cards that Conductor holds (conductor#447).
  """
  @spec read_grant(String.t(), GrantLine.context()) :: GrantLine.result()
  defdelegate read_grant(line, context \\ %{offer: nil, cards: []}), to: GrantLine, as: :read

  @doc """
  The Cards that `cards`, the text of the TechLead's Command `offer_move`, names (`Conductor.Authorizer.GrantLine`,
  conductor#447), or `{:error, :no_cards}`.
  """
  @spec read_offer(term()) :: {:ok, [String.t(), ...]} | {:error, :no_cards}
  defdelegate read_offer(cards), to: GrantLine, as: :offer
end
