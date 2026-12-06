defmodule Conductor.Inputs.API.Pipeline do
  @moduledoc """
  The plug in front of each route of `Conductor.Inputs.API.Router`: it takes only JSON, then the Authenticator proves
  the caller (401). The Router holds the routes, and this module holds what runs before them, so the Router stays
  under the limit of 10 dependencies of guides/architecture/changing-code.md (conductor#222).

  Its option is the kind of caller: `:role` for each Command, Query and hook, and `:gitea` for each webhook of Gitea.
  """

  @behaviour Plug

  alias Conductor.Inputs.API.Authenticator

  @impl Plug
  @spec init(:role | :gitea) :: :role | :gitea
  def init(kind), do: Authenticator.init(kind)

  @impl Plug
  @spec call(Plug.Conn.t(), :role | :gitea) :: Plug.Conn.t()
  def call(conn, kind) do
    conn = Phoenix.Controller.accepts(conn, ["json"])
    if conn.halted, do: conn, else: Authenticator.call(conn, kind)
  end
end
