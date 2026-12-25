defmodule Conductor.Inputs.API.SessionHooks do
  @moduledoc """
  The part of `Conductor.Inputs.API.HookRoute` that hands each hook of an AI session to the EngineerState Sensor
  (`Conductor.Inputs.Sensors.EngineerState`, conductor#121). The session is the one of the token: the Card of an
  Engineer token, or `:tech_lead` for the TechLead's. The Owner has no session, so nothing of the Owner is recorded.
  The StateKeeper stamps each hook with the time of its last `Clock` Fact.
  """

  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.Sensors.EngineerState

  @doc """
  Hands a hook that the route answered with success to the Sensor, once: a hook whose reply names its record has it
  already. A `stop` whose reply the scan refused (the mark `refused` of `Conductor.Inputs.API.OutputScanRoute`) ends
  no turn: the session goes on, so it records nothing. A `pre_tool_use` whose call the tool policy refused (the mark
  `refused` of `Conductor.Inputs.API.PreToolUseRoute`) runs no tool, so it records nothing either: an Engineer's
  refused question dialog opens no dialog (conductor#650). It never reads the body of the reply, which a server that sent
  it no longer holds.
  """
  @spec recorded(Plug.Conn.t(), String.t()) :: Plug.Conn.t()
  def recorded(%{assigns: %{recorded: _hook}} = conn, _name), do: conn

  def recorded(%{status: status} = conn, name) when status in 200..201 do
    unless name in ["stop", "pre_tool_use"] and conn.assigns[:refused], do: record(conn)
    conn
  end

  def recorded(conn, _name), do: conn

  @doc """
  Records the hook of `conn` and replies with what the Sensor recorded: its session, hook, sequence number and time, or
  null for a late hook of an older session of the Card (conductor#764). A
  Role with no session gets 403, and a hook input with no hook name gets 422.
  """
  @spec reply(Plug.Conn.t()) :: Plug.Conn.t()
  def reply(conn), do: answer(conn, record(conn))

  defp answer(%{assigns: %{scope: scope}} = conn, nil),
    do:
      Reply.refuse(
        conn,
        403,
        "the Role #{scope.role} has no session to send #{conn.path_params["name"]}"
      )

  defp answer(conn, %{} = hook) do
    conn
    |> Plug.Conn.assign(:recorded, hook)
    |> Reply.json(200, %{recorded: json(hook)})
  end

  defp answer(conn, :late), do: Reply.json(conn, 200, %{recorded: nil})

  defp answer(conn, :ignored),
    do: Reply.refuse(conn, 422, "the hook needs the field hook_event_name")

  defp answer(conn, :no_time),
    do: Reply.refuse(conn, 503, "Conductor has no time from its Clock yet: send the hook again")

  defp record(conn) do
    case session(conn.assigns.scope) do
      nil ->
        nil

      session ->
        with {:ok, hook} <- EngineerState.record(session, conn.params), do: hook
    end
  end

  defp json(hook),
    do: %{
      session: if(hook.session == :tech_lead, do: "tech-lead", else: hook.session),
      hook: hook.hook,
      seq: hook.seq,
      at: DateTime.to_unix(hook.at)
    }

  # The session of `scope`: the Card of an Engineer, `:tech_lead`, or nil for a Role with no session.
  defp session(%{role: :engineer, card: card}) when is_binary(card), do: card
  defp session(%{role: :tech_lead}), do: :tech_lead
  defp session(_scope), do: nil
end
