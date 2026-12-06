defmodule Conductor.Test.APIRequests do
  @moduledoc """
  The requests of the feature tests of the API (conductor#97, conductor#72): a caller of the API, as its Linux user and
  its token, and a Card whose column the StateKeeper holds, so an Engineer token of it holds.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.Runtime,
      Conductor.Test.LinuxUserHeader
    ],
    exports: []

  import Plug.Conn, only: [put_req_header: 3]

  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.LinuxUserHeader

  @doc "The request `conn` of the caller with Linux user `user` and the bearer `token` (none for nil), to this machine's API."
  @spec as(Plug.Conn.t(), String.t(), String.t() | nil) :: Plug.Conn.t()
  def as(conn, user, token) do
    conn =
      %{conn | host: "localhost"}
      |> put_req_header("accept", "application/json")
      |> LinuxUserHeader.put(user)

    if token, do: put_req_header(conn, "authorization", "Bearer " <> token), else: conn
  end

  @doc """
  Sends a Clock Fact of the time now, as the Clock's first read does at a start (conductor#126): the API reads the
  time from the StateKeeper. The tests turn that first read off, so each test that reads the time sends its own, inside
  its sandbox. It waits for the writes of the Stops, so none runs after the sandbox ends.
  """
  @spec clock_fact() :: :ok
  def clock_fact do
    :ok = StateKeeper.update_time(%Clock{now: DateTime.truncate(DateTime.utc_now(), :second)})
    _state = :sys.get_state(StateKeeper)
    :ok
  end

  @doc "A new Card whose Column Fact the StateKeeper holds: `column`."
  @spec card_in(String.t()) :: String.t()
  def card_in(column) do
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = StateKeeper.update(%Column{card: card, column: column})
    card
  end
end
