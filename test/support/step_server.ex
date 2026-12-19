defmodule Conductor.StepServer do
  @moduledoc """
  Lets a browser test change the world of its feature test while the page stays open (conductor#569): `serve/1` starts
  a small HTTP server on a free port of 127.0.0.1, and each `POST /<step>` runs the function of that step in the
  server's own process, then answers 204. The spec waits for the answer, so the change is done when it reads the page.

  The functions run outside the test process: the test must share its sandbox of the database (`async: false`).
  """

  @behaviour Plug

  import ExUnit.Callbacks, only: [start_supervised!: 1]

  import Plug.Conn

  @doc "Starts the server with `steps`, each name with its function: the base URL, such as `http://127.0.0.1:4321/`."
  @spec serve(%{String.t() => (-> any())}) :: String.t()
  def serve(steps) do
    server =
      start_supervised!(
        {Bandit, plug: {__MODULE__, steps}, ip: :loopback, port: 0, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    "http://127.0.0.1:#{port}/"
  end

  @impl Plug
  def init(steps), do: steps

  @impl Plug
  def call(%Plug.Conn{method: "POST", path_info: [name]} = conn, steps) do
    case Map.fetch(steps, name) do
      {:ok, step} ->
        _result = step.()
        send_resp(conn, 204, "")

      :error ->
        send_resp(conn, 404, "no step #{name}")
    end
  end

  def call(conn, _steps), do: send_resp(conn, 404, "")
end
