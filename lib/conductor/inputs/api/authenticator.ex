defmodule Conductor.Inputs.API.Authenticator do
  @moduledoc """
  Proves who sent each request of the API, before any Command, Query or Sensor gets it
  (guides/architecture/security-and-policy.md, section 2; docs/decisions/0024-api-and-authenticator.md). It answers
  401 with the reason for a caller it cannot prove. The Authorizer decides after it (403).

  - `plug Authenticator, :role` proves a Role from the Linux user of the local connection and the token
    (`Authorization: Bearer <token>`); `Authenticator.Account` holds the rules. The proved Scope goes into
    `conn.assigns.scope`.
  - `plug Authenticator, :gitea` proves a webhook of Gitea by its signature; `Authenticator.Signature` checks it.

  Config (`config :conductor, Conductor.Inputs.API.Authenticator`): `owner`, the Owner's Linux user;
  `gitea_webhook_secret`; and `linux_user`, the module that reads the Linux user (default `Authenticator.ProcNet`).
  """

  import Plug.Conn

  alias Conductor.Inputs.API.Authenticator.Account
  alias Conductor.Inputs.API.Authenticator.ProcNet
  alias Conductor.Inputs.API.Authenticator.Signature
  alias Conductor.Inputs.API.Reply

  @doc "The proof the plug checks: `:role` or `:gitea`."
  @spec init(:role | :gitea) :: :role | :gitea
  def init(kind) when kind in [:role, :gitea], do: kind

  @doc "Proves the caller of `conn`; or refuses it with 401, the reason, and halts."
  @spec call(Plug.Conn.t(), :role | :gitea) :: Plug.Conn.t()
  def call(conn, :role) do
    reader = Keyword.get(settings(), :linux_user, ProcNet)

    with {:ok, user} <- reader.peer_user(conn),
         {:ok, scope} <-
           Account.scope(user, bearer(conn),
             owner: settings()[:owner],
             conductor: reader.own_user()
           ) do
      assign(conn, :scope, scope)
    else
      {:error, reason} -> Reply.refuse(conn, 401, reason)
    end
  end

  def call(conn, :gitea) do
    case Signature.check(conn, settings()[:gitea_webhook_secret]) do
      :ok -> conn
      {:error, reason} -> Reply.refuse(conn, 401, reason)
    end
  end

  defp bearer(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> String.trim(token)
      _none -> nil
    end
  end

  defp settings, do: Application.get_env(:conductor, __MODULE__, [])
end
