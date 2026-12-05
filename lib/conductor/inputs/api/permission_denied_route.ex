defmodule Conductor.Inputs.API.PermissionDeniedRoute do
  @moduledoc """
  The route of a refusal by the AI Coding Tool's own guard: `POST /api/hooks/permission_denied` (conductor#222;
  docs/decisions/20261205191436-a-guard-refusal-is-a-wait.md). Claude Code runs the PermissionDenied hook of an Engineer session
  after its auto mode classifier refused a tool call, and the hook script sends the hook input with the session's
  token, so the Authenticator proves the Engineer first.

  The body is the hook input of Claude Code: `tool_name`, `tool_input` and `reason`. Only the Engineer of a Card sends
  it (`:report_refusal`), for the Card of its token. The Refusals Sensor records it, and the reply says whether a Wait
  for the TechLead starts: `201` with `{"recorded": true}`, or `200` with `{"recorded": false, "why": ...}` for a call
  that no line of the Card names, or for the same call on the same commit again. The hook script prints nothing for
  it: the refusal stands.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.Sensors.Refusals

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Records the refusal that the body names; or refuses it."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{params: %{"tool_name" => tool, "reason" => reason} = params} = conn, _opts)
      when is_binary(tool) and is_binary(reason) do
    scope = conn.assigns.scope

    case Authorizer.authorize(scope, :report_refusal, scope.card) do
      :ok ->
        reply(conn, Refusals.record(scope.card, tool, tool_input(params), reason))

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "only the Engineer of a Card reports a refusal of its guard")
    end
  end

  def call(conn, _opts),
    do:
      Reply.refuse(conn, 422, "the hook permission_denied needs the fields tool_name and reason")

  defp reply(conn, :recorded), do: Reply.json(conn, 201, %{recorded: true})

  defp reply(conn, :repeat),
    do: not_recorded(conn, "the same call on the same commit of the Card waits already")

  defp reply(conn, :not_named), do: not_recorded(conn, "no line of the Card names the call")

  defp reply(conn, :error),
    do: Reply.refuse(conn, 503, "the StateKeeper could not record the refusal")

  defp not_recorded(conn, why), do: Reply.json(conn, 200, %{recorded: false, why: why})

  defp tool_input(%{"tool_input" => %{} = input}), do: input
  defp tool_input(_params), do: %{}
end
