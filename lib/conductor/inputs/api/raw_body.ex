defmodule Conductor.Inputs.API.RawBody do
  @moduledoc """
  Keeps the raw body of a webhook while `Plug.Parsers` reads it (the `body_reader` of the Endpoint), because the
  Authenticator checks Gitea's signature on the exact bytes Gitea sent. It keeps the body of `/api/webhooks/...` only;
  the parsers' length limit bounds it.
  """

  @doc "Reads the body as `Plug.Conn.read_body/2` does, and keeps each part of a webhook's body."
  @spec read_body(Plug.Conn.t(), keyword()) ::
          {:ok | :more, binary(), Plug.Conn.t()} | {:error, term()}
  def read_body(%Plug.Conn{path_info: ["api", "webhooks" | _rest]} = conn, opts) do
    # A read error goes back to `Plug.Parsers` as it is.
    with {status, part, conn} when status in [:ok, :more] <- Plug.Conn.read_body(conn, opts),
         do:
           {status, part,
            Plug.Conn.put_private(conn, __MODULE__, [Map.get(conn.private, __MODULE__, []), part])}
  end

  def read_body(conn, opts), do: Plug.Conn.read_body(conn, opts)

  @doc "The raw body that `read_body/2` kept: an empty binary for a request with none."
  @spec of(Plug.Conn.t()) :: binary()
  def of(conn), do: conn.private |> Map.get(__MODULE__, []) |> IO.iodata_to_binary()
end
