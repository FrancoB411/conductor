defmodule Conductor.Test.LinuxUserHeader do
  @moduledoc """
  The Linux user of a test request, for the Authenticator of the API (conductor#97). config/test.exs names this module
  in place of `Conductor.Inputs.API.Authenticator.ProcNet`, which reads the kernel's socket tables: a test makes no
  Linux user, so its request names one in the header `x-test-linux-user`. Only the tests read this header.
  """

  # Its own top-level boundary: it implements the Linux user reader of the Authenticator, and only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Inputs.API],
    exports: []

  alias Plug.Conn

  @behaviour Conductor.Inputs.API.Authenticator.LinuxUser

  @header "x-test-linux-user"
  @conductor "conductor-test"

  @doc "The request `conn` as one of Linux user `user`."
  @spec put(Conn.t(), String.t()) :: Conn.t()
  def put(conn, user), do: Conn.put_req_header(conn, @header, user)

  @doc "The Owner's Linux user of the test config."
  @spec owner() :: String.t()
  def owner, do: Application.fetch_env!(:conductor, Conductor.Inputs.API.Authenticator)[:owner]

  @doc "The Linux user that runs Conductor in the tests."
  @spec conductor() :: String.t()
  def conductor, do: @conductor

  @doc "The Linux user of the Engineer of `card` (`<repo>#<n>`): `card-<repo>-<n>` (conductor#107)."
  @spec card_user(String.t()) :: String.t()
  def card_user(card), do: "card-" <> String.replace(card, "#", "-")

  @impl true
  def peer_user(conn) do
    case Conn.get_req_header(conn, @header) do
      [user] -> {:ok, user}
      [] -> {:error, "no local socket: the test request names no Linux user"}
    end
  end

  @impl true
  def own_user, do: @conductor
end
