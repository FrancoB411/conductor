defmodule Conductor.Inputs.API.HookRoute do
  @moduledoc """
  The route of the hooks of a session's AI coding tool: `POST /api/hooks/<name>`, with the hook input as the JSON body
  (guides/architecture/tool-policy.md, section 3; conductor#72). The hook script of the ClaudeCode Adapter sends it
  with the session's token, so the Authenticator proves the TechLead or the Engineer first.

  - `pre_tool_use`: before each tool call of the session. `Conductor.Inputs.API.PreToolUseRoute` answers it: allow,
    or deny with the `use` line of the rule; and for an Engineer's comment, the comment with the mark from=engineer
    (conductor#350).
  - `user_prompt_submit`: each prompt of a session. For the TechLead it is each line of its chat, which it hands to
    `Conductor.Inputs.API.OwnerLine`: only a line whose sender is the Owner, as `Conductor.Core.EngineerState.from/2`
    names it (conductor#524), reaches the grant reader, and grants when it names a grant or a withdraw. A line of
    Conductor, of the TechLead or of the AI Coding Tool, a line of a subagent, and an Owner line that names no grant
    grant nothing, and the reply says why. With the query `answer=claude_code`, as the hook script asks, the reply to a
    line of the Owner is the reminder of the detail levels (`Conductor.Inputs.SessionStart.reminder/0`, conductor#310)
    in the form of a Claude Code UserPromptSubmit hook, which the script prints as it is; the line still grants. For an
    Engineer the reply names the hook that the EngineerState Sensor recorded (conductor#121).
  - `notification`: each notice of a session, such as a permission dialog (conductor#121). The reply names the hook
    that the EngineerState Sensor recorded.

  - `session_start`: at the start of each session of the TechLead (conductor#204) and of an Engineer (conductor#126),
    also after a restart and a `/clear`. Only those Roles and the Owner may ask (`:start_session`). It hands the write
    of the session's settings (`Conductor.Inputs.API.SettingsJob`), so a new session drops each rule that a live grant
    of its Account lifts. The TechLead's reply is the text of `Conductor.Inputs.SessionStart`, which names each Check
    that the TechLead can run again, in the form of a Claude Code SessionStart hook, so the session reads it as
    context; the hook script prints it as it is. Each start, also after a `/clear` or a compaction, gives the session
    its task again (conductor#81): the TechLead's text names its newest hand-off, and an Engineer's reply is
    `Conductor.Inputs.SessionStart.engineer/1`, its first prompt with the Card of its token and the guide.
  - `subagent_start`: at the start of each subagent of the TechLead or of an Engineer (conductor#81). Only those Roles
    may ask (`:start_subagent`). The reply is the communication style guide (`Conductor.Inputs.SessionStart.subagent/0`)
    in the form of a Claude Code SubagentStart hook, which the hook script prints as it is.

  The hook `session_end` of an Engineer session has a route of its own, `Conductor.Inputs.API.SessionEndRoute`
  (conductor#117), and so has its hook `permission_denied`, `Conductor.Inputs.API.PermissionDeniedRoute`
  (conductor#222). This route hands the hooks `stop` and `post_tool_use` to `Conductor.Inputs.API.OutputScanRoute`
  (conductor#226). Before that, a `post_tool_use` of the question tool in the TechLead's own session hands each option
  that the Owner clicked to `Conductor.Inputs.API.OwnerLine`, which reads the question tool (conductor#507); the reply
  stays the scan's.

  It hands each hook of a session of the TechLead or of an Engineer that it answers with success to the EngineerState
  Sensor (`Conductor.Inputs.API.SessionHooks`, conductor#121), for the session of the token: the Card of an
  Engineer token, or `:tech_lead`. A `stop` whose reply the scan refuses does not end the turn, so it records no `Stop`.
  The hook script prints no reply of `notification`, and of `user_prompt_submit` only the reminder: Claude Code reads
  only the replies of the hooks above.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.OutputScanRoute
  alias Conductor.Inputs.API.OwnerLine
  alias Conductor.Inputs.API.PreToolUseRoute
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.API.SessionHooks
  alias Conductor.Inputs.API.SettingsJob
  alias Conductor.Inputs.SessionStart
  alias Conductor.Runtime.StateKeeper

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc """
  Answers the hook that the path names, and hands it to the EngineerState Sensor; or refuses it. The Sensor records
  the hook before the reply goes out, so a caller that has the reply finds the hook recorded (conductor#376).
  """
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{path_params: %{"name" => name}} = conn, opts),
    do:
      conn
      |> Plug.Conn.register_before_send(&SessionHooks.recorded(&1, name))
      |> route(name, opts)

  defp route(%{params: %{"tool_name" => tool}} = conn, "pre_tool_use", _opts)
       when is_binary(tool),
       do: PreToolUseRoute.call(conn, tool, tool_input(conn.params))

  defp route(conn, "pre_tool_use", _opts),
    do: Reply.refuse(conn, 422, "the hook pre_tool_use needs the field tool_name")

  defp route(conn, "user_prompt_submit", _opts), do: user_prompt_submit(conn, conn.assigns.scope)

  # A notice of a session, the TechLead's or an Engineer's (conductor#121), and the end of a turn on an error, such as a
  # lost login (conductor#564).
  defp route(conn, "notification", _opts), do: SessionHooks.reply(conn)
  defp route(conn, "stop_failure", _opts), do: SessionHooks.reply(conn)
  defp route(conn, "session_start", _opts), do: session_start(conn, conn.assigns.scope)
  defp route(conn, "subagent_start", _opts), do: subagent_start(conn, conn.assigns.scope)

  # The scan of a reply and of a tool output (conductor#226). The Owner's click on an option of the question tool in the
  # TechLead's session grants first (conductor#507); the reply is the scan's alone.
  defp route(conn, "post_tool_use", opts) do
    OwnerLine.clicked(conn.assigns.scope, conn.params)
    OutputScanRoute.call(conn, opts)
  end

  defp route(conn, "stop", opts), do: OutputScanRoute.call(conn, opts)

  defp route(conn, name, _opts), do: Reply.refuse(conn, 404, "no hook named #{name}")

  # An Engineer's prompt starts its turn (conductor#121); a line of the TechLead's chat may also grant.
  defp user_prompt_submit(conn, %{role: :engineer}), do: SessionHooks.reply(conn)

  defp user_prompt_submit(conn, scope) do
    case {Authorizer.authorize(scope, :relay_owner_line), conn.params} do
      {{:error, :unauthorized}, _params} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not relay_owner_line")

      {:ok, %{"agent_id" => agent}} when is_binary(agent) ->
        nothing(conn, "a subagent's line is not the Owner's: it grants nothing")

      {:ok, %{"prompt" => line}} when is_binary(line) ->
        owner_line(conn, OwnerLine.typed(line))

      {:ok, _params} ->
        Reply.refuse(conn, 422, "the hook user_prompt_submit needs the field prompt")
    end
  end

  # The hook script asks with `answer=claude_code`: each line of the Owner then gets the reminder of the detail levels
  # as context, in the form of a Claude Code UserPromptSubmit hook, which the script prints as it is (conductor#310).
  # The grant of the line is recorded already. A line of another sender gets no reminder (conductor#524). Any other
  # caller gets the reply of the grant.
  defp owner_line(conn, {:not_owner, sender}),
    do: nothing(conn, "a line of the sender #{sender} is not the Owner's: it grants nothing")

  defp owner_line(%{query_params: %{"answer" => "claude_code"}} = conn, _granted),
    do:
      Reply.json(conn, 200, %{
        hookSpecificOutput: %{
          hookEventName: "UserPromptSubmit",
          additionalContext: SessionStart.reminder()
        }
      })

  defp owner_line(conn, granted), do: relay(conn, granted)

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

  # Each session gets its task again, also after a `/clear` or a compaction (conductor#81). The Owner has no session.
  defp started(%{role: :engineer, card: card}) when is_binary(card),
    do: context("SessionStart", SessionStart.engineer(card))

  defp started(%{role: :tech_lead}), do: context("SessionStart", SessionStart.text())
  defp started(_scope), do: %{settings: "handed"}

  # A subagent of the TechLead or of an Engineer gets the communication style guide (conductor#81).
  defp subagent_start(conn, scope) do
    case Authorizer.authorize(scope, :start_subagent) do
      :ok ->
        Reply.json(conn, 200, context("SubagentStart", SessionStart.subagent()))

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not start_subagent")
    end
  end

  defp context(event, text),
    do: %{hookSpecificOutput: %{hookEventName: event, additionalContext: text}}

  defp relay(conn, {:granted, grant}), do: Reply.json(conn, 201, %{granted: grant})
  defp relay(conn, {:withdrawn, ended}), do: Reply.json(conn, 200, %{withdrawn: ended})
  defp relay(conn, {:error, reason}), do: nothing(conn, reason)

  # Most lines of the chat are no grant: the hook did its job, and the reply says that the line granted nothing.
  defp nothing(conn, reason), do: Reply.json(conn, 200, %{granted: nil, reason: reason})

  defp tool_input(%{"tool_input" => %{} = input}), do: input
  defp tool_input(_params), do: %{}
end
