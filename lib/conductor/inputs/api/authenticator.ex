defmodule Conductor.Inputs.API.Authenticator do
  @moduledoc """
  Proves who sent each request of the API, before any Command, Query or Sensor gets it
  (guides/architecture/security-and-policy.md, section 2; docs/decisions/0029-api-and-authenticator.md). It answers
  401 with the reason for a caller it cannot prove, and 503 with `retry-after` for an Engineer whose Card's column
  Conductor has not read since its start (conductor#649). The Authorizer decides after it (403).

  - `plug Authenticator, :role` proves a Role from the Linux user of the local connection and the token
    (`Authorization: Bearer <token>`); `Authenticator.Account` holds the rules. The proved Scope goes into
    `conn.assigns.scope`.
  - `plug Authenticator, :gitea` proves a webhook of Gitea by its signature; `Authenticator.Signature` checks it.

  Before either proof, it refuses a request that a browser can send for a page of another site: one with an `Origin`
  or a `Sec-Fetch-Site` header, one with a body whose content type is not exactly `application/json`, and a Role's
  request whose `Host` is not this machine's loopback name. Any local process of the Owner's Linux user passes as the Owner, so a browser of the Owner must not
  reach the API in his name.

  Config (`config :conductor, Conductor.Inputs.API.Authenticator`): `owner`, the Owner's Linux user;
  `gitea_webhook_secret`; and `linux_user`, the module that reads the Linux user (default `Authenticator.ProcNet`).
  """

  import Plug.Conn

  alias Conductor.Inputs.API.Authenticator.Account
  alias Conductor.Inputs.API.Authenticator.ProcNet
  alias Conductor.Inputs.API.Authenticator.Signature
  alias Conductor.Inputs.API.Reply

  # The seconds after which a caller tries again when its Account waits on a read of the Board (conductor#649).
  @retry_after "10"

  # The names of this machine in a Role's request.
  @loopback ["localhost", "127.0.0.1", "::1", "[::1]"]

  @doc """
  The Scope of the Owner on the pages of Conductor, such as the Progress page (conductor#182): the Owner's Account of
  the config, with no proof. The pages only read, and Conductor listens on 127.0.0.1 only, so only a user of this
  machine opens them; the Owner decided on 2026-12-07 that `/progress` is local only and needs no login. A page sends
  no Command with it: a Command of the Owner goes through the API and its proof.
  """
  @spec page_scope() :: Conductor.Scope.t()
  def page_scope, do: Conductor.Scope.for_account(settings()[:owner], :owner)

  @doc "The proof the plug checks: `:role` or `:gitea`."
  @spec init(:role | :gitea) :: :role | :gitea
  def init(kind) when kind in [:role, :gitea], do: kind

  @doc "Proves the caller of `conn`; or refuses it with 401, the reason, and halts."
  @spec call(Plug.Conn.t(), :role | :gitea) :: Plug.Conn.t()
  def call(conn, kind) do
    case not_from_browser(conn, kind) do
      :ok -> prove(conn, kind)
      {:error, reason} -> Reply.refuse(conn, 401, reason)
    end
  end

  defp prove(conn, :role) do
    reader = Keyword.get(settings(), :linux_user, ProcNet)

    with {:ok, user} <- reader.peer_user(conn),
         {:ok, scope} <-
           Account.scope(user, bearer(conn),
             owner: settings()[:owner],
             conductor: reader.own_user()
           ) do
      assign(conn, :scope, scope)
    else
      {:error, reason} ->
        Reply.refuse(conn, 401, reason)

      {:retry, reason} ->
        conn |> put_resp_header("retry-after", @retry_after) |> Reply.refuse(503, reason)
    end
  end

  defp prove(conn, :gitea) do
    case Signature.check(conn, settings()[:gitea_webhook_secret]) do
      :ok -> conn
      {:error, reason} -> Reply.refuse(conn, 401, reason)
    end
  end

  # A browser sends `Origin` with each cross-site request and each POST. A form of another site cannot send a JSON body
  # without asking first (CORS), and the API answers no such ask. A page of a domain that points at 127.0.0.1 (DNS
  # rebinding) sends its own name as `Host`.
  defp not_from_browser(conn, kind) do
    case Enum.find_value([&origin/2, &fetch_site/2, &body/2, &host/2], & &1.(conn, kind)) do
      nil -> :ok
      reason -> {:error, reason}
    end
  end

  defp origin(conn, _kind) do
    if get_req_header(conn, "origin") != [],
      do:
        "a browser sent this request (it has an Origin header): the API takes no request from a browser"
  end

  # A browser sends `Sec-Fetch-Site` with each request, a GET too; a local tool does not.
  defp fetch_site(conn, _kind) do
    if get_req_header(conn, "sec-fetch-site") != [],
      do:
        "a browser sent this request (it has a Sec-Fetch-Site header): the API takes no request from a browser"
  end

  defp body(%{method: method}, _kind) when method in ["GET", "HEAD"], do: nil

  # The content type is `application/json`, alone or with its parameters after `;`.
  defp body(conn, _kind) do
    case get_req_header(conn, "content-type") do
      ["application/json"] -> nil
      ["application/json;" <> _parameters] -> nil
      _other -> "the body is not application/json: the API takes only a JSON body"
    end
  end

  defp host(conn, :role) when conn.host not in @loopback,
    do: "the host #{conn.host} is not this machine: call the API at localhost or 127.0.0.1"

  defp host(_conn, _kind), do: nil

  defp bearer(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> String.trim(token)
      _none -> nil
    end
  end

  defp settings, do: Application.get_env(:conductor, __MODULE__, [])
end
