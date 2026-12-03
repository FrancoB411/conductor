defmodule Conductor.Inputs.API.GiteaWebhook do
  @moduledoc """
  The route of Gitea's webhooks: `POST /api/webhooks/gitea`, after the Authenticator checked the signature. The
  webhook is only a signal (docs/decisions/0024-api-and-authenticator.md): the route hands the Card it names to the
  Board Sensor, which reads that Card from Gitea at once. The 10 s reconcile of the Poller stays as the backstop.

  It answers 202 with the Card when the Sensor read it, 422 for an event that names no Card, and 502 when the read
  fails, so no webhook gets 200 for nothing.
  """

  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.Sensors.Board

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Reads the Card that the webhook names, and answers what happened."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts) do
    event = conn |> Plug.Conn.get_req_header("x-gitea-event") |> List.first("an unnamed event")

    case card(conn.body_params) do
      nil ->
        Reply.refuse(conn, 422, "the Gitea event #{event} names no Card, so no Sensor read")

      card ->
        case Board.read(card) do
          :ok ->
            Reply.json(conn, 202, %{read: card})

          {:error, why} ->
            Reply.refuse(conn, 502, "the Board Sensor could not read #{card}: #{inspect(why)}")
        end
    end
  end

  # The Card of an issue event (an issue, its comments, labels or Board column): `<repo>#<n>`.
  # shortcut: the shape of an issue event of Gitea, with no recorded Board-move webhook yet (conductor#97); record one
  # into test/cassettes and match it here.
  defp card(%{"issue" => %{"number" => number}, "repository" => %{"name" => repo}})
       when is_integer(number) and is_binary(repo),
       do: "#{repo}##{number}"

  defp card(_body), do: nil
end
