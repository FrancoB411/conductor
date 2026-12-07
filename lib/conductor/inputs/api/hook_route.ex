defmodule Conductor.Inputs.API.HookRoute do
  @moduledoc """
  The route of the hooks of a session's AI coding tool: `POST /api/hooks/<name>`, with the hook input as the JSON body
  (guides/architecture/tool-policy.md, section 3; conductor#72). The hook script of the ClaudeCode Adapter sends it
  with the session's token, so the Authenticator proves the TechLead or the Engineer first.

  - `pre_tool_use`: before each tool call of the session. `Conductor.Inputs.API.ToolCall` builds the call, with the
    labels of the Card it names and, for an Engineer's file tool, the facts of its file (conductor#126). The Authorizer
    answers for the call with the live grants of the Account: `{"decision": "allow"}`, or `{"decision": "deny", "rule": ..., "use": ...}`. A call that a live grant
    lets run counts one use of the grant, and the reply names the grant. With the query `answer=claude_code`, a deny
    is the output of a Claude Code PreToolUse hook, which the hook script prints as it is.
  - `user_prompt_submit`: each prompt of a session. For the TechLead it is each line of its chat: a line that names a
    grant or a withdraw is the Owner's (`Conductor.Inputs.API.Grants`); any other line, and a line of a subagent,
    grants nothing, and the reply says why. For an Engineer the reply names the hook that the EngineerState Sensor
    recorded (conductor#121).
  - `notification`: each notice of a session, such as a permission dialog (conductor#121). The reply names the hook
    that the EngineerState Sensor recorded.

  - `session_start`: at the start of each session of the TechLead (conductor#204) and of an Engineer (conductor#126),
    also after a restart and a `/clear`. Only those Roles and the Owner may ask (`:start_session`). It hands the write
    of the session's settings (`Conductor.Inputs.API.SettingsJob`), so a new session drops each rule that a live grant
    of its Account lifts. The TechLead's reply is the text of `Conductor.Inputs.SessionStart`, which names each Check
    that the TechLead can run again, in the form of a Claude Code SessionStart hook, so the session reads it as
    context; the hook script prints it as it is. An Engineer's reply gives no context.

  The hook `session_end` of an Engineer session has a route of its own, `Conductor.Inputs.API.SessionEndRoute`
  (conductor#117), and so has its hook `permission_denied`, `Conductor.Inputs.API.PermissionDeniedRoute`
  (conductor#222). This route hands the hooks `stop` and `post_tool_use` to `Conductor.Inputs.API.OutputScanRoute`
  (conductor#226).

  It hands each hook of a session of the TechLead or of an Engineer that it answers with success to the EngineerState
  Sensor (`Conductor.Inputs.Sensors.EngineerState`, conductor#121), for the session of the token: the Card of an
  Engineer token, or `:tech_lead`. A `stop` whose reply the scan refuses does not end the turn, so it records no `Stop`.
  The hook script prints no reply of `user_prompt_submit` and `notification`: Claude Code reads only the replies of the
  hooks above.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Grants
  alias Conductor.Inputs.API.OutputScanRoute
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.API.SettingsJob
  alias Conductor.Inputs.API.ToolCall
  alias Conductor.Inputs.SessionStart
  alias Conductor.Inputs.Sensors.EngineerState
  alias Conductor.Runtime.StateKeeper

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Answers the hook that the path names, and hands it to the EngineerState Sensor; or refuses it."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{path_params: %{"name" => name}} = conn, opts),
    do: conn |> route(name, opts) |> recorded(name)

  defp route(%{params: %{"tool_name" => tool}} = conn, "pre_tool_use", _opts)
       when is_binary(tool),
       do: pre_tool_use(conn, tool, tool_input(conn.params))

  defp route(conn, "pre_tool_use", _opts),
    do: Reply.refuse(conn, 422, "the hook pre_tool_use needs the field tool_name")

  defp route(conn, "user_prompt_submit", _opts), do: user_prompt_submit(conn, conn.assigns.scope)
  defp route(conn, "notification", _opts), do: notification(conn, conn.assigns.scope)
  defp route(conn, "session_start", _opts), do: session_start(conn, conn.assigns.scope)

  # The scan of a reply and of a tool output before the Owner sees them (conductor#226).
  defp route(conn, name, opts) when name in ["stop", "post_tool_use"],
    do: OutputScanRoute.call(conn, opts)

  defp route(conn, name, _opts), do: Reply.refuse(conn, 404, "no hook named #{name}")

  # Hands a hook that the route answered with success to the EngineerState Sensor, once: a hook whose reply names its
  # record has it already. A refused reply ends no turn: the session goes on.
  defp recorded(%{assigns: %{recorded: _hook}} = conn, _name), do: conn

  defp recorded(%{status: status} = conn, name) when status in 200..201 do
    unless name == "stop" and refused?(conn), do: record(conn)
    conn
  end

  defp recorded(conn, _name), do: conn

  defp refused?(conn),
    do: String.starts_with?(IO.iodata_to_binary(conn.resp_body), ~s({"decision":"block"))

  # The hook of the session of the token, for the Sensor: nil for a Role with no session, such as the Owner.
  defp record(conn) do
    case session(conn.assigns.scope) do
      nil -> nil
      session -> with({:ok, hook} <- EngineerState.record(session, conn.params), do: hook)
    end
  end

  defp session(%{role: :engineer, card: card}) when is_binary(card), do: card
  defp session(%{role: :tech_lead}), do: :tech_lead
  defp session(_scope), do: nil

  # A hook whose reply names what the Sensor recorded.
  defp reply_recorded(conn) do
    case record(conn) do
      %{} = hook ->
        conn
        |> Plug.Conn.assign(:recorded, hook)
        |> Reply.json(200, %{
          recorded: %{
            session: if(hook.session == :tech_lead, do: "tech-lead", else: hook.session),
            hook: hook.hook,
            seq: hook.seq,
            at: DateTime.to_unix(hook.at)
          }
        })

      _none ->
        Reply.refuse(conn, 422, "the hook needs the field hook_event_name")
    end
  end

  # A notice of a session: the TechLead's or an Engineer's (conductor#121).
  defp notification(conn, scope) do
    if session(scope),
      do: reply_recorded(conn),
      else: Reply.refuse(conn, 403, "the Role #{scope.role} has no session to send a notification")
  end

  defp pre_tool_use(conn, tool, input) do
    scope = conn.assigns.scope
    call = ToolCall.of(scope, tool, input)
    at = StateKeeper.now()
    live = Grants.live(scope.account, at)
    grants = Enum.map(live, &%{rule: &1.rule, card: &1.card})

    case Authorizer.authorize_command(scope, call, grants) do
      :ok ->
        Reply.json(conn, 200, %{decision: "allow"})

      {:granted, rule} ->
        Reply.json(conn, 200, %{decision: "allow", granted: use(live, rule, call, at)})

      {:refused, rule, use} ->
        Reply.json(conn, 200, deny(conn.query_params, rule, use))

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not run_command")
    end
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

  # An Engineer's prompt starts its turn (conductor#121); a line of the TechLead's chat may also grant.
  defp user_prompt_submit(conn, %{role: :engineer} = scope) do
    if session(scope),
      do: reply_recorded(conn),
      else: Reply.refuse(conn, 403, "the Engineer token names no Card")
  end

  defp user_prompt_submit(conn, scope) do
    case {Authorizer.authorize(scope, :relay_owner_line), conn.params} do
      {{:error, :unauthorized}, _params} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not relay_owner_line")

      {:ok, %{"agent_id" => agent}} when is_binary(agent) ->
        nothing(conn, "a subagent's line is not the Owner's: it grants nothing")

      {:ok, %{"prompt" => line}} when is_binary(line) ->
        relay(conn, Grants.record(Grants.owner(), line, "tech lead chat"))

      {:ok, _params} ->
        Reply.refuse(conn, 422, "the hook user_prompt_submit needs the field prompt")
    end
  end

  # Each session start hands the write of the session's settings, with the live grants of its Account and, for an
  # Engineer, the locked files of its Card (conductor#126). The TechLead's session also gets its context.
  defp session_start(conn, scope) do
    case Authorizer.authorize(scope, :start_session) do
      :ok ->
        :ok =
          SettingsJob.hand(
            scope.account,
            "session-start-#{session_id(conn.params)}-#{StateKeeper.now()}"
          )

        Reply.json(conn, 200, started(scope))

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not start_session")
    end
  end

  # Claude Code names each session, also the one after a `/clear`, so each start is its own job.
  defp session_id(%{"session_id" => id}) when is_binary(id), do: id
  defp session_id(_params), do: "none"

  defp started(%{role: :engineer}), do: %{settings: "handed"}

  defp started(_scope),
    do: %{
      hookSpecificOutput: %{
        hookEventName: "SessionStart",
        additionalContext: SessionStart.text()
      }
    }

  defp relay(conn, {:granted, grant}), do: Reply.json(conn, 201, %{granted: grant})
  defp relay(conn, {:withdrawn, ended}), do: Reply.json(conn, 200, %{withdrawn: ended})
  defp relay(conn, {:error, reason}), do: nothing(conn, reason)

  # Most lines of the chat are no grant: the hook did its job, and the reply says that the line granted nothing.
  defp nothing(conn, reason), do: Reply.json(conn, 200, %{granted: nil, reason: reason})

  defp tool_input(%{"tool_input" => %{} = input}), do: input
  defp tool_input(_params), do: %{}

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
