defmodule Conductor.Runtime.LoginWatch do
  @moduledoc """
  Copies the Claude login of Conductor's user to each running Engineer when the login file changes (conductor#564), in
  place of a timer that copied it every 5 minutes. An event, not a clock, starts each copy.

  It watches the folder of the login file through inotify (the `file_system` library, as Phoenix live reload watches
  files), since Claude Code writes the login to a temporary file and renames it over the old one: a watch of the file
  itself would end at the first rename. Each event of the login file starts a wait of `settle` milliseconds, and the
  events of one write within that wait give one copy (`run`). An event of any other file of the folder copies nothing.

  The app starts it when config enables the Pollers, as it started the Poller of the logins before. A start of an
  Engineer still writes the login (`ClaudeCode.CardHome`), and a lost login stops the Card with `logged-out`, whose
  restart writes the login again (`Conductor.Core.Stops`). So a watch that cannot start, such as with no `inotifywait`
  on the PATH, logs the error and copies nothing, and Conductor works on.

  **Bound:** one copy for each change of the login file, a few times a day; each copy writes one file into the home of
  each running Engineer. The process keeps one timer at most.
  """

  use GenServer

  require Logger

  @default_settle 500

  @doc """
  The children of the app's supervisor: one watch of each file of `files` whose change runs `run`, when `pollers`, the
  config of the Pollers, enables them; else none. So a PR preview, dev and the tests copy no login.
  """
  @spec children(keyword(), [Path.t()], (-> term())) :: [Supervisor.child_spec()]
  def children(pollers, files, run) do
    if Keyword.get(pollers, :enabled, false),
      do:
        for(
          path <- files,
          do: Supervisor.child_spec({__MODULE__, path: path, run: run}, id: {__MODULE__, path})
        ),
      else: []
  end

  @doc """
  Starts the watch with `opts`: `path`, the login file; `run`, the copy (zero arity); `settle`, the wait in
  milliseconds that joins the events of one write; `watch`, which starts the watcher of a folder and subscribes the
  caller (`FileSystem` when not given).
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @impl true
  def init(opts) do
    path = Path.expand(Keyword.fetch!(opts, :path))
    watch = Keyword.get(opts, :watch, &file_system/1)

    case watch.(Path.dirname(path)) do
      {:ok, _watcher} ->
        :ok

      other ->
        Logger.error(
          "Conductor cannot watch the Claude login #{path}: #{inspect(other)}. A start or a restart of an " <>
            "Engineer still writes the login."
        )
    end

    {:ok,
     %{
       path: path,
       run: Keyword.fetch!(opts, :run),
       settle: Keyword.get(opts, :settle, @default_settle),
       timer: nil
     }}
  end

  @impl true
  def handle_info({:file_event, _watcher, {changed, _events}}, state) do
    if Path.expand(changed) == state.path and state.timer == nil,
      do: {:noreply, %{state | timer: Process.send_after(self(), :copy, state.settle)}},
      else: {:noreply, state}
  end

  def handle_info({:file_event, _watcher, :stop}, state), do: {:noreply, state}

  def handle_info(:copy, state) do
    state.run.()
    {:noreply, %{state | timer: nil}}
  end

  # The watcher of `dir` through inotify, with this process subscribed to its events.
  defp file_system(dir) do
    with {:ok, watcher} <- FileSystem.start_link(dirs: [dir]),
         :ok <- FileSystem.subscribe(watcher),
         do: {:ok, watcher}
  end
end
