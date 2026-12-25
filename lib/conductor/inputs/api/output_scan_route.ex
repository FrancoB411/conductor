defmodule Conductor.Inputs.API.OutputScanRoute do
  @moduledoc """
  The routes of the scan of a session's reply and tool output (conductor#226; guides/architecture/tool-policy.md,
  section 3). The Stop hook runs after the Owner sees the reply: its refusal makes the session write it again. The routes: `POST /api/hooks/stop` and `POST /api/hooks/post_tool_use`. The hook
  script of the ClaudeCode Adapter sends the hook input of Claude Code with the session's token, so the Authenticator
  proves the TechLead or the Engineer first (`:scan_output`). `Conductor.Inputs.API.HookRoute` hands both hooks to
  it.

  - `stop`: at the end of each turn, with the reply in `last_assistant_message`. A reply that holds a secret form or a
    session path, or a reply of the TechLead that breaks a reply rule, gets `{"decision": "block", "reason": ...}`, the
    output of a Claude Code Stop hook, which the hook script prints as it is: Claude Code then goes on with the turn,
    and the session writes the reply again. The reason names each rule, never a secret. A TechLead reply that proposes
    a fix also needs a true `Checked:` line (conductor#310), whose files `Conductor.Inputs.OutputScan` reads. With `stop_hook_active`, the
    turn goes on after a refusal already, and the reply passes: the hook refuses once per turn.
  - `post_tool_use`: after each tool call, with the output in `tool_response`. An output that holds a secret form or a
    session path gets `{"decision": "block", "reason": ...}`, the output of a Claude Code PostToolUse hook, whose
    reason the session reads: never show it to the Owner. The tool call ran already; nothing undoes it.

  Every other reply is `{"checked": ...}`, which the hook script never prints. The scan is in
  `Conductor.Inputs.OutputScan`.

  Each refusal and each warning adds one to the count of each rule that it names (`StateKeeper.count_refusals/3`,
  conductor#761). The reply never waits for the count.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.OutputScan
  alias Conductor.Runtime.StateKeeper

  @doc "Scans the reply or the tool output that the body holds; or refuses the request."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{path_params: %{"name" => name}} = conn, _opts) do
    scope = conn.assigns.scope

    case Authorizer.authorize(scope, :scan_output) do
      :ok ->
        scan(conn, name, conn.params)

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "the Role #{scope.role} may not scan_output")
    end
  end

  defp scan(conn, "stop", %{"stop_hook_active" => true}),
    do: passed(conn, "the hook refused a reply of this turn already")

  defp scan(conn, "stop", %{"last_assistant_message" => reply}) when is_binary(reply),
    do: decide(conn, OutputScan.stop(conn.assigns.scope, reply))

  defp scan(conn, "stop", _params),
    do: Reply.refuse(conn, 422, "the hook stop needs the field last_assistant_message")

  defp scan(conn, "post_tool_use", %{"tool_response" => output}),
    do: decide(conn, OutputScan.tool_output(text(output)))

  defp scan(conn, "post_tool_use", _params),
    do: Reply.refuse(conn, 422, "the hook post_tool_use needs the field tool_response")

  defp decide(conn, nil), do: Reply.json(conn, 200, %{checked: true})

  # `decision` first: the hook script prints a reply that starts with it, so the order of the keys is fixed. The conn
  # keeps the mark `refused`, so the hook route records no end of a turn that goes on (conductor#121): a server that
  # sent the reply no longer holds its body.
  defp decide(conn, %{reason: reason, rules: rules}) do
    :ok = StateKeeper.count_refusals(conn.path_params["name"], rules, conn.assigns.scope.role)

    conn
    |> Plug.Conn.assign(:refused, true)
    |> Reply.json(200, Jason.OrderedObject.new(decision: "block", reason: reason))
  end

  defp passed(conn, why), do: Reply.json(conn, 200, %{checked: false, why: why})

  # The text of a tool output: each string in it, one per line. So a JSON key such as `"tokens"` of the output's own
  # form never counts as a secret name.
  defp text(output) when is_binary(output), do: output

  defp text(output) when is_map(output),
    do: output |> Map.values() |> Enum.map_join("\n", &text/1)

  defp text(output) when is_list(output), do: Enum.map_join(output, "\n", &text/1)
  defp text(_other), do: ""
end
