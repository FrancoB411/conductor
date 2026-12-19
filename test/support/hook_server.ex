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

  A test that needs the hook's answer sets `hook_secs/0` as the hook's give-up time: a live session's hook gives up
  after 2 s, and on a loaded CI runner the API can take longer (conductor#445). The option `delay_ms` of the server
  makes it answer each request that much later: an API on a loaded runner.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, ConductorWeb, Conductor.Test.LinuxUserHeader, Conductor.Tokens],
    exports: []

  @behaviour Plug

  alias Conductor.Test.LinuxUserHeader
  alias ConductorWeb.Endpoint

  # The hook's give-up time in a test: more than twice the 4 s of a slow API in the scenario of conductor#445.
  @hook_secs 10

  @doc "The give-up time, in seconds, of the hook of a test that needs the hook's answer."
  @spec hook_secs() :: pos_integer()
  def hook_secs, do: @hook_secs

  @doc """
  The child spec of the server on a free port, with the options `opts` (`delay_ms`); `url/1` names its URL once it
  runs.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) do
    Supervisor.child_spec({Bandit, plug: {__MODULE__, opts}, ip: :loopback, port: 0},
      id: __MODULE__
    )
  end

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
  The context that the SessionStart hook of `session` gives with the hook input `source`, such as `clear` or `compact`,
  as Claude Code reads it (conductor#81, conductor#595).
  """
  @spec start_text(%{settings: map(), dir: String.t()}, String.t()) :: String.t()
  def start_text(session, source) do
    input = %{"session_id" => "s-#{source}", "source" => source, "cwd" => session.dir}
    {out, 0} = run_hook(session, input, "SessionStart")

    %{"hookSpecificOutput" => %{"hookEventName" => "SessionStart", "additionalContext" => text}} =
      Jason.decode!(out)

    text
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
  def call(conn, opts) do
    Process.sleep(Keyword.get(opts, :delay_ms, 0))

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
