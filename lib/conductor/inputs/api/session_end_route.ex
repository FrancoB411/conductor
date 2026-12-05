defmodule Conductor.Inputs.API.SessionEndRoute do
  @moduledoc """
  The route of the end of an Engineer session: `POST /api/hooks/session_end` (conductor#117;
  guides/architecture/tool-policy.md, section 5). The session wrapper of the ClaudeCode Adapter sends it when the AI
  Coding Tool ends, also after a crash, with the session's token, so the Authenticator proves the Engineer first.

  The body is `{"card": "<repo>#<n>", "exit_code": 0..255, "started_at": <Unix seconds>}`. Only the Engineer of that
  Card may send it (`:end_session`), so a token of one Card records nothing for another: the Authorizer refuses it
  with 403. The SessionEnd Sensor counts the tokens of the session and records the Fact; the reply (201) holds it.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.Sensors.SessionEnd

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Records the end of the session that the body names; or refuses it."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(
        %{params: %{"card" => card, "exit_code" => code, "started_at" => started}} = conn,
        _opts
      )
      when is_binary(card) and code in 0..255 and is_integer(started) and started > 0 do
    case Authorizer.authorize(conn.assigns.scope, :end_session, card) do
      :ok ->
        {:ok, fact} = SessionEnd.record(card, code, started)

        Reply.json(conn, 201, %{
          recorded: %{
            card: fact.card,
            exit_code: fact.exit_code,
            started_at: fact.started_at,
            ended_at: fact.ended_at,
            tokens: fact.tokens
          }
        })

      {:error, :unauthorized} ->
        Reply.refuse(conn, 403, "only the Engineer of #{card} sends the end of its session")
    end
  end

  def call(conn, _opts),
    do:
      Reply.refuse(
        conn,
        422,
        "the hook session_end needs card, exit_code (0 to 255) and started_at (Unix seconds)"
      )
end
