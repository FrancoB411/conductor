defmodule Conductor.DeployPage do
  @moduledoc """
  The web page of a standby in the tests of conductor#40: it answers 200, as the home page of a copy that started
  does. `serve/0` starts it on a free port, and gives the port.
  """

  @behaviour Plug

  import ExUnit.Callbacks, only: [start_supervised!: 1]

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts), do: Plug.Conn.send_resp(conn, 200, "the page of the standby")

  @doc "Starts the page on a free port of 127.0.0.1, for this test only, and gives the port."
  def serve do
    pid =
      start_supervised!(
        {Bandit, plug: __MODULE__, ip: {127, 0, 0, 1}, port: 0, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    port
  end
end
