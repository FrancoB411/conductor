defmodule Conductor.Inputs.API.Authenticator.Signature do
  @moduledoc """
  Checks the signature of a webhook of Gitea: `X-Gitea-Signature` is the hex HMAC-SHA256 of the raw body, with the
  webhook secret that Conductor and Gitea share (`GITEA_WEBHOOK_SECRET`). With no secret, Conductor takes no webhook.
  """

  alias Conductor.Inputs.API.RawBody

  @doc "`:ok` when the signature of `conn` matches `secret`, else why not."
  @spec check(Plug.Conn.t(), String.t() | nil) :: :ok | {:error, String.t()}
  def check(_conn, secret) when secret in [nil, ""],
    do: {:error, "Conductor has no webhook secret (GITEA_WEBHOOK_SECRET), so it takes no webhook"}

  def check(conn, secret) do
    case Plug.Conn.get_req_header(conn, "x-gitea-signature") do
      [signature] ->
        expected =
          :crypto.mac(:hmac, :sha256, secret, RawBody.of(conn)) |> Base.encode16(case: :lower)

        if Plug.Crypto.secure_compare(expected, String.downcase(signature)),
          do: :ok,
          else: {:error, "the signature does not match Conductor's webhook secret"}

      _none ->
        {:error, "no X-Gitea-Signature: the webhook signature is missing"}
    end
  end
end
