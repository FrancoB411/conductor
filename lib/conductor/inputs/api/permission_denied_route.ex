defmodule Conductor.Inputs.API.PermissionDeniedRoute do
  @moduledoc """
  The route of a refusal by the AI Coding Tool's own guard: `POST /api/hooks/permission_denied` (conductor#222,
  conductor#512; docs/decisions/20261217230830-a-refusal-holds-only-while-the-engineer-is-stuck.md). Claude Code runs
  the PermissionDenied hook of an Engineer session after its auto mode classifier refused a tool call, and the hook
  script sends the hook input with the session's token, so the Authenticator proves the Engineer first.

  The body is the hook input of Claude Code: `tool_name`, `tool_input` and `reason`. Only the Engineer of a Card sends
  it (`:report_refusal`), for the Card of its token. The route hands it to the EngineerState Sensor as one hook of the
  session (`Conductor.Inputs.API.SessionHooks`), with its sequence number like every other hook, and the reply names
  what the Sensor recorded. The Engineer's state then holds the refused call until a later hook moves past it. The hook
  script prints nothing for it: the refusal stands.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.API.SessionHooks

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Records the refusal that the body names as a hook of the Engineer's session; or refuses it."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{params: %{"tool_name" => tool, "reason" => reason}} = conn, _opts)
      when is_binary(tool) and is_binary(reason) do
    scope = conn.assigns.scope

    case Authorizer.authorize(scope, :report_refusal, scope.card) do
      :ok ->
        conn
        |> Map.update!(:params, &Map.put(&1, "hook_event_name", "PermissionDenied"))
        |> SessionHooks.reply()

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "only the Engineer of a Card reports a refusal of its guard")
    end
  end

  def call(conn, _opts),
    do:
      Reply.refuse(conn, 422, "the hook permission_denied needs the fields tool_name and reason")
end
