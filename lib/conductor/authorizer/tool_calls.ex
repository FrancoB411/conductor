defmodule Conductor.Authorizer.ToolCalls do
  @moduledoc """
  Answers the tool policy for one tool call of a session (guides/architecture/tool-policy.md, section 1; conductor#72).
  It asks the action `:run_command` of `Conductor.Authorizer.Policy`, and on a refusal names the deny rule that
  refused the call and its `use` line. Only `Conductor.Authorizer` calls it.
  """

  alias Conductor.Authorizer.Policy
  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope

  # The Roles whose sessions the tool policy covers: the Adapter writes the deny rules into their settings.
  @session_roles [:tech_lead, :engineer]

  # The deny rules of the tool policy, in the order of the action `:run_command` of the policy: one `deny refused_by:`
  # each, with the Roles it refuses. A `deny refused_by: <rule>` refuses each session Role; one that also names
  # `role: <role>` refuses that Role only. The policy is the one list; ToolPolicy holds what each rule matches.
  @deny_rules for child <- Policy.get_rule(:conductor_run_command).expression.children,
                  rule <-
                    (case child do
                       %Spek.Not{expression: %Spek.Check{fun: :refused_by, args: [_s, _o, id]}} ->
                         [{id, @session_roles}]

                       # Spek reads `not (refused_by and role)` as `not refused_by or not role`.
                       %Spek.AnyOf{
                         children: [
                           %Spek.Not{
                             expression: %Spek.Check{fun: :refused_by, args: [_s, _o, id]}
                           },
                           %Spek.Not{expression: %Spek.Check{fun: :role, args: [_rs, _ro, role]}}
                         ]
                       } ->
                         [{id, [role]}]

                       # The `allow role:` lines: any of the Roles.
                       %Spek.AnyOf{children: [%Spek.Check{fun: :role} | _] = roles} ->
                         if Enum.all?(roles, &match?(%Spek.Check{fun: :role}, &1)),
                           do: [],
                           else:
                             raise(
                               ArgumentError,
                               "unknown allow shape in :run_command: #{inspect(child)}"
                             )

                       # A new deny option must not drop out of the list without a word: the compile fails.
                       other ->
                         raise ArgumentError,
                               "unknown rule shape in :run_command: #{inspect(other)}"
                     end),
                  do: rule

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
    matching = matching(scope, call)

    lifted = Enum.filter(matching, &lifted?(&1, call, grants))

    case {Policy.authorize(:conductor_run_command, scope, %{call: call, lifted: lifted}),
          Policy.authorize(:conductor_run_command, scope)} do
      {:ok, :ok} when lifted == [] -> :ok
      {:ok, :ok} -> {:granted, hd(lifted)}
      # The policy allows the Role, so a deny rule refused the call.
      {{:error, :unauthorized}, :ok} -> refused(hd(matching -- lifted), call)
      {_answer, {:error, :unauthorized}} -> {:error, :unauthorized}
    end
  end

  # The deny rules that match `call` for the Role of `scope`. A rule of one Role refuses only that Role; a rule of
  # every session also meets the Owner, as the policy says.
  defp matching(scope, call) do
    for {id, roles} <- @deny_rules,
        scope.role in roles or roles == @session_roles,
        ToolPolicy.refuses?(id, call),
        do: id
  end

  # A rule with no grant words, such as an Engineer's file rules (conductor#126), is never lifted.
  defp lifted?(rule, call, grants) do
    name = Atom.to_string(rule)

    ToolPolicy.rule(rule).grant != nil and
      Enum.any?(grants, &(&1.rule == name and &1.card in [nil, call.card]))
  end

  defp refused(rule, call), do: {:refused, rule, ToolPolicy.use(rule, call)}

  @doc "The deny rules of the sessions of `role`, in order; a Role that runs no session has none."
  @spec deny_rules(Scope.role()) :: [ToolPolicy.rule()]
  def deny_rules(role),
    do: for({id, roles} <- @deny_rules, role in roles, do: ToolPolicy.rule(id))
end
