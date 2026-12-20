defmodule Conductor.Start.Browser do
  @moduledoc """
  The browser step of `make start` (conductor#363): when Conductor answers at its start page, the start opens that page
  in the browser of the Owner, so the Owner needs no path to find Conductor.

  The start finds the first browser opener on PATH. On WSL (`WSL_DISTRO_NAME` is set) it takes the Windows browser
  first: `wslview`, then `explorer.exe`. Then `xdg-open`, then `open` (macOS). With no opener, or when Conductor does
  not answer in time, the start says the URL to open, and the start does not fail.

  A start by systemd opens no browser: the unit (`priv/systemd/conductor.service`) sets `CONDUCTOR_BROWSER=off`. The
  start then says the address of the start page into the journal of the unit, and `conductor start` prints that line
  (conductor#622).

  **Bound:** it writes nothing. It waits at most `:wait_ms` for each start.
  """

  @wsl_openers ["wslview", "explorer.exe", "/mnt/c/Windows/explorer.exe"]
  @openers ["xdg-open", "open"]

  @typedoc """
  The outside effects, each of which a test replaces: `find` gives the path of a program or nil, `answers?` says if
  the URL answers, `run` runs the opener, `wait_ms` is the longest wait for an answer and `step_ms` the time between
  two tries.
  """
  @type tools :: %{
          find: (String.t() -> String.t() | nil),
          answers?: (String.t() -> boolean()),
          run: (String.t(), [String.t()] -> term()),
          wait_ms: non_neg_integer(),
          step_ms: pos_integer()
        }

  @doc """
  Opens the start page in the browser when it answers, by the env `env` of the start: the lines that the start says.
  """
  @spec open(%{String.t() => String.t()}, tools()) :: [String.t()]
  def open(%{"CONDUCTOR_BROWSER" => "off"} = env, _tools),
    do: ["start: open the start page: #{start_page(env)}"]

  def open(env, tools) do
    url = start_page(env)

    case Enum.find_value(openers(env), tools.find) do
      nil ->
        ["start: no browser opener is on PATH. Open the start page: #{url}"]

      opener ->
        if wait(url, tools, tools.wait_ms) do
          tools.run.(opener, [url])
          ["start: the browser opens the start page: #{url}"]
        else
          ["start: Conductor did not answer at #{url} yet. Open the start page when it does."]
        end
    end
  end

  # The URL of the start page: the front door, the fixed address of the copy that holds the lock, or the port of Blue in
  # `env` when the config has no front door.
  defp start_page(env) do
    port =
      Application.fetch_env!(:conductor, Conductor.Runtime.Deploy)[:front_door] || env["PORT"]

    "http://127.0.0.1:#{port}/"
  end

  defp openers(env) do
    if env["WSL_DISTRO_NAME"] in [nil, ""], do: @openers, else: @wsl_openers ++ @openers
  end

  defp wait(url, tools, left) do
    cond do
      tools.answers?.(url) ->
        true

      left <= 0 ->
        false

      true ->
        Process.sleep(tools.step_ms)
        wait(url, tools, left - tools.step_ms)
    end
  end

  # The real effects. The opener is a fixed program name of this module, and the URL is Conductor's own, never text
  # of a Card or a user. The start on the workstation is their smoke test.
  # coveralls-ignore-start
  # sobelow_skip ["CI.System"]
  @doc "The real tools: PATH, a TCP connect to the host and port of the URL, and the opener's own process."
  @spec tools() :: tools()
  def tools do
    %{
      find: &System.find_executable/1,
      answers?: &answers?/1,
      run: fn program, args -> System.cmd(program, args, stderr_to_stdout: true) end,
      wait_ms: 60_000,
      step_ms: 500
    }
  end

  defp answers?(url) do
    %URI{host: host, port: port} = URI.parse(url)

    case :gen_tcp.connect(String.to_charlist(host), port, [], 1_000) do
      {:ok, socket} ->
        :gen_tcp.close(socket)
        true

      {:error, _} ->
        false
    end
  end

  # coveralls-ignore-stop
end
