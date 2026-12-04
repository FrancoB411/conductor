defmodule Conductor.Authorizer.ToolCalls do
  @moduledoc """
  Answers the tool policy for one tool call of a session (guides/architecture/tool-policy.md, section 1; conductor#72).
  It asks the action `:run_command` of `Conductor.Authorizer.Policy`, and on a refusal names the deny rule that
  refused the call and its `use` line. Only `Conductor.Authorizer` calls it.
  """

  alias Conductor.Authorizer.Policy
  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope

  # The deny rules of the tool policy, in the order of the action `:run_command` of the policy: one `deny refused_by:`
  # each. The policy is the one list; ToolPolicy holds what each rule matches.
  @deny_rules for %Spek.Not{expression: %Spek.Check{fun: :refused_by, args: [_s, _o, id]}} <-
                    Policy.get_rule(:conductor_run_command).expression.children,
                  do: id

  # The Roles whose sessions the tool policy covers: the Adapter writes the deny rules into their settings.
  @session_roles [:tech_lead, :engineer]

  @typedoc "A live grant, as the tool policy reads it: the deny rule it lifts, and its Card or nil."
  @type grant :: %{rule: String.t(), card: String.t() | nil}

  @doc """
  The answer of the tool policy for `call`, one tool call of the session of `scope`, when `grants` are the live grants
  of its Account:

  - `:ok` when no deny rule refuses the call;
  - `{:granted, rule}` when the deny rule `rule` refuses it, and a live grant lifts that rule for the call's Card;
  - `{:refused, rule, use}` when the deny rule `rule` refuses it: `use` names the tool that does the job;
  - `{:error, :unauthorized}` for a Role that the policy does not allow to run a command.
  """
  @spec authorize_command(Scope.t(), ToolPolicy.call(), [grant()]) ::
          :ok | {:granted, atom()} | {:refused, atom(), String.t()} | {:error, :unauthorized}
  def authorize_command(%Scope{} = scope, call, grants) do
    matching = Enum.filter(@deny_rules, &ToolPolicy.refuses?(&1, call))
    lifted = Enum.filter(matching, &lifted?(&1, call, grants))

    case {Policy.authorize(:conductor_run_command, scope, %{call: call, lifted: lifted}),
          Policy.authorize(:conductor_run_command, scope)} do
      {:ok, :ok} when lifted == [] -> :ok
      {:ok, :ok} -> {:granted, hd(lifted)}
      # The policy allows the Role, so a deny rule refused the call.
      {{:error, :unauthorized}, :ok} -> refused(hd(matching -- lifted))
      {_answer, {:error, :unauthorized}} -> {:error, :unauthorized}
    end
  end

  defp lifted?(rule, call, grants) do
    name = Atom.to_string(rule)
    Enum.any?(grants, &(&1.rule == name and &1.card in [nil, call.card]))
  end

  defp refused(rule), do: {:refused, rule, ToolPolicy.rule(rule).use}

  @doc "The deny rules of the sessions of `role`, in order; a Role that runs no session has none."
  @spec deny_rules(Scope.role()) :: [ToolPolicy.rule()]
  def deny_rules(role) when role in @session_roles, do: Enum.map(@deny_rules, &ToolPolicy.rule/1)
  def deny_rules(_role), do: []
end
