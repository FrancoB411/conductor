defmodule Conductor.Test.HookServer do
  @moduledoc """
  A real HTTP server of Conductor's Endpoint on a free port of 127.0.0.1, for the tests of the hook of the tool policy
  (conductor#72). The hook script calls it with curl, as it calls the running Conductor. The test config reads the
  Linux user of a request from a test header (`Conductor.Test.LinuxUserHeader`); curl sends none, so this server puts
  it on each request before the Endpoint gets it. On the workstation, the hook of an Engineer runs as its Card's Linux
  user (conductor#107), and only the TechLead's runs as the Linux user of Conductor (conductor#273). So a request with
  an Engineer token gets the header of its Card's user, and each other request that of the Linux user of Conductor.

  `silent/0` opens a port that takes each connection and never answers: an API that does not answer in time.
  `run_hook/2` runs the hook of a session as Claude Code runs it.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, ConductorWeb, Conductor.Test.LinuxUserHeader, Conductor.Tokens],
    exports: []

  @behaviour Plug

  alias Conductor.Test.LinuxUserHeader
  alias ConductorWeb.Endpoint

  @doc "The child spec of the server on a free port; `url/1` names its URL once it runs."
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_arg),
    do: Supervisor.child_spec({Bandit, plug: __MODULE__, ip: :loopback, port: 0}, id: __MODULE__)

  @doc "The URL of the running server `pid`."
  @spec url(pid()) :: String.t()
  def url(pid) do
    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    "http://127.0.0.1:#{port}"
  end

  @doc """
  A port that takes each connection and never answers: the URL and the process that holds it. The test stops the
  process.
  """
  @spec silent() :: {String.t(), pid()}
  def silent do
    test = self()

    pid =
      spawn_link(fn ->
        {:ok, socket} = :gen_tcp.listen(0, [:binary, ip: {127, 0, 0, 1}, active: false])
        {:ok, port} = :inet.port(socket)
        send(test, {:silent_port, port})
        hold(socket, [])
      end)

    receive do
      {:silent_port, port} -> {"http://127.0.0.1:#{port}", pid}
    end
  end

  # Takes each connection and keeps it open, with no answer.
  defp hold(socket, open) do
    {:ok, client} = :gen_tcp.accept(socket)
    hold(socket, [client | open])
  end

  @doc """
  Runs the hook `event` of a session's settings (PreToolUse unless named), as Claude Code runs it: the command in a
  shell from the session's folder `dir`, the hook input `call` as JSON on stdin. It gives the output and the exit
  status.
  """
  @spec run_hook(%{settings: map(), dir: String.t()}, map(), String.t()) ::
          {String.t(), non_neg_integer()}
  def run_hook(%{settings: settings, dir: dir}, call, event \\ "PreToolUse") do
    [%{"hooks" => [%{"command" => command}]}] = settings["hooks"][event]
    input = Path.join(dir, "hook-input.json")
    File.write!(input, Jason.encode!(Map.put(call, "hook_event_name", event)))

    # The path is quoted for the shell: a folder of a test, named by its scenario, can hold a quote.
    System.cmd("sh", ["-c", command <> " < '" <> String.replace(input, "'", "'\\''") <> "'"],
      cd: dir
    )
  end

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn
    |> LinuxUserHeader.put(user(conn))
    |> Endpoint.call(Endpoint.init([]))
  end

  # The Linux user whose process sends the request on the workstation: the Card's user for an Engineer token.
  defp user(conn) do
    with ["Bearer " <> token] <- Plug.Conn.get_req_header(conn, "authorization"),
         {:ok, {:engineer, card}} <- Conductor.Tokens.verify(token) do
      LinuxUserHeader.card_user(card)
    else
      _other -> LinuxUserHeader.conductor()
    end
  end
end
