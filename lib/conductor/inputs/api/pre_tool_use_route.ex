defmodule Conductor.Inputs.API.PreToolUseRoute do
  @moduledoc """
  The route of the hook `pre_tool_use`: `POST /api/hooks/pre_tool_use`, before each tool call of a session
  (guides/architecture/tool-policy.md, section 3; conductor#72). `Conductor.Inputs.API.HookRoute` hands the hook to it.

  `Conductor.Inputs.API.ToolCall` builds the call, with the labels of the Card it names and, for an Engineer's file
  tool, the facts of its file (conductor#126). The Authorizer answers for the call with the live grants of the Account:
  `{"decision": "allow"}`, or `{"decision": "deny", "rule": ..., "use": ...}`. A call that a live grant lets run counts
  one use of the grant, and the reply names the grant. With the query `answer=claude_code`, a deny is the output of a
  Claude Code PreToolUse hook, which the hook script prints as it is.

  A refused call is marked `refused`: the tool never runs, so the hook changes no state of the session, and an
  Engineer's refused question dialog never makes it wait on the Owner (conductor#650). It adds one to the count of its
  rule (`StateKeeper.count_refusals/3`, conductor#761), and the reply never waits for the count.

  An Engineer's comment write that the Authorizer allows gets its input with the mark from=engineer
  (`Conductor.Inputs.API.EngineerComment`, conductor#350): with `answer=claude_code`, as the `updatedInput` of an
  allow that the hook script prints; else as the `input` of the reply.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.EngineerComment
  alias Conductor.Inputs.API.Grants
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.API.ToolCall
  alias Conductor.Runtime.StateKeeper

  @doc "Answers the tool call `tool` with `input` of the session of the request's scope."
  @spec call(Plug.Conn.t(), String.t(), map()) :: Plug.Conn.t()
  def call(conn, tool, input) do
    scope = conn.assigns.scope
    call = ToolCall.of(scope, tool, input)
    at = StateKeeper.now()
    live = Grants.live(scope.account, at)
    grants = for grant <- live, do: %{rule: grant.rule, card: grant.card}

    case Authorizer.authorize_command(scope, call, grants) do
      :ok ->
        Reply.json(conn, 200, allow(conn.query_params, scope, call, %{decision: "allow"}))

      {:granted, rule} ->
        granted = %{decision: "allow", granted: use(live, rule, call, at)}
        Reply.json(conn, 200, allow(conn.query_params, scope, call, granted))

      {:refused, rule, use} ->
        refuse(conn, rule, use)

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not run_command")
    end
  end

  # The tool never runs, so the hook opens no dialog: the mark `refused` tells `Conductor.Inputs.API.SessionHooks` to
  # record nothing (conductor#650).
  defp refuse(conn, rule, use) do
    :ok =
      StateKeeper.count_refusals("pre_tool_use", [Atom.to_string(rule)], conn.assigns.scope.role)

    conn
    |> Plug.Conn.assign(:refused, true)
    |> Reply.json(200, deny(conn.query_params, rule, use))
  end

  # The hook script of Claude Code asks with `answer=claude_code`, and prints the reply as it is: Claude Code then runs
  # no such command and shows the `use` line to the session. So the script needs no JSON tool.
  defp deny(%{"answer" => "claude_code"}, _rule, use),
    do: %{
      hookSpecificOutput: %{
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: use
      }
    }

  defp deny(_query, rule, use), do: %{decision: "deny", rule: rule, use: use}

  # An Engineer's comment write gets the mark from=engineer (conductor#350): Claude Code runs the tool with the
  # `updatedInput`, which needs the decision allow. The Authorizer allowed the call already. Any other call keeps
  # `reply`, and the hook script prints nothing for it.
  defp allow(query, %{role: :engineer}, call, reply) do
    case {EngineerComment.marked(call.tool, call.input), query} do
      {nil, _query} ->
        reply

      {marked, %{"answer" => "claude_code"}} ->
        %{
          hookSpecificOutput: %{
            hookEventName: "PreToolUse",
            permissionDecision: "allow",
            updatedInput: marked
          }
        }

      {marked, _query} ->
        Map.put(reply, :input, marked)
    end
  end

  defp allow(_query, _scope, _call, reply), do: reply

  # Counts one use of the grant that lifts `rule` for the call.
  defp use(live, rule, call, at),
    do:
      Grants.use(
        live,
        rule,
        %{card: call.card, tool: call.tool, command: ToolCall.command(call)},
        at
      )
end
