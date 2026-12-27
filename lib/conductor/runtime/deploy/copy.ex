defmodule Conductor.Runtime.Deploy.Copy do
  @moduledoc """
  The two copies of Conductor, Blue and Green (guides/architecture/ui-and-operations.md, section 4). Each copy is a
  git worktree of `<home>/repo` in its own folder, `<home>/blue` and `<home>/green`, with its own web port: Blue
  4011, Green 4012. The home, `~/conductor`, also holds the lock folder, the database and the Deploy files.

  **Bound:** the home holds at most 9 Deploy files (guides/architecture/capacity.md): the build log, the server log,
  the old server log and the smoke result of each copy, and the failed-commit file. After 1,000 Deploys it holds these
  9 files. A Deploy keeps the last `log_bytes` (10 MB) of the build output in the build log, and the server of the copy
  adds only the lines it writes before Logger starts and as it ends: Logger writes to the server log,
  `<home>/server-<copy>.log`. The server log moves to the old server log at `log_bytes`, so the two server logs of a copy hold at
  most 20 MB, and those of both copies 40 MB, after any uptime (config/runtime.exs).

  **Remover:** each Deploy writes the build log and the smoke result of its copy new. Logger's file handler deletes the
  old server log when it moves the server log. A Deploy that passes deletes the failed-commit file, which holds at most
  about 4 KB (`error_chars` of the error and of the log tail).

  The values come from `config :conductor, Conductor.Runtime.Deploy`. A copy of Conductor started with
  `CONDUCTOR_COPY=blue` or `green` is that copy; a copy started with neither (the tests, a PR preview, production on
  Coolify) is no copy, takes no lock and deploys nothing.
  """

  alias Conductor.Adapters.Shell

  @typedoc "The name of a copy."
  @type t :: String.t()

  @doc """
  The other copy: the free one while `copy` works.

      iex> Conductor.Runtime.Deploy.Copy.other("blue")
      "green"
      iex> Conductor.Runtime.Deploy.Copy.other("green")
      "blue"
  """
  @spec other(t()) :: t()
  def other("blue"), do: "green"
  def other("green"), do: "blue"

  @doc "The copy that this Conductor is, from config, or nil."
  @spec current() :: t() | nil
  def current, do: config(:copy)

  @doc "The folder of `copy`: a git worktree of `<home>/repo`."
  @spec dir(t()) :: Path.t()
  def dir(copy), do: file(copy)

  @doc "The commit that the folder of `copy` holds: `{:ok, sha}` or `{:error, why}`."
  @spec commit(t()) :: {:ok, String.t()} | {:error, String.t()}
  def commit(copy), do: Shell.head(dir(copy))

  @doc "The web port of `copy`."
  @spec port(t()) :: pos_integer()
  def port(copy), do: Map.fetch!(config(:ports), copy)

  @doc "The lock file: the copy that holds it with `flock` does the work."
  @spec lock_file() :: Path.t()
  def lock_file, do: file("lock/conductor.lock")

  @doc """
  The line of the lock file: the copy that took the lock last, and its commit; `""` when there is none. The copy that
  takes the lock writes it (`Conductor.Runtime.Deploy.Lock`), and the line stays after that copy lets go of the lock.
  """
  @spec lock_line() :: String.t()
  # The path comes from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def lock_line do
    case File.read(lock_file()) do
      {:ok, text} -> String.trim(text)
      {:error, _} -> ""
    end
  end

  @doc """
  The copy that holds the lock now, and its commit: `{:ok, %{copy: copy, commit: commit}}`, or `:none` when no process
  holds the lock file.
  """
  @spec holder() :: {:ok, %{copy: t(), commit: String.t()}} | :none
  def holder do
    with true <- Shell.held?(lock_file()),
         [copy, commit] when copy in ["blue", "green"] <- String.split(lock_line()) do
      {:ok, %{copy: copy, commit: commit}}
    else
      _ -> :none
    end
  end

  @doc """
  The build log of `copy`. A Deploy writes it new and keeps its last `log_bytes`; the copy that the Deploy starts adds
  the output of its server that Logger does not write: the lines before Logger starts, and its last words.
  """
  @spec build_log(t()) :: Path.t()
  def build_log(copy), do: file("build-#{copy}.log")

  @doc "The file that holds the result of the smoke test of `copy`."
  @spec smoke_file(t()) :: Path.t()
  def smoke_file(copy), do: file("smoke-#{copy}")

  @doc """
  The file that names the last commit that failed its Deploy, its failed step, why, and the end of the build log
  (conductor#213). A Deploy that passes deletes it.
  """
  @spec failed_file() :: Path.t()
  def failed_file, do: file("deploy-failed")

  defp file(name), do: Path.join(Path.expand(config(:home)), name)

  @doc "A value of `config :conductor, Conductor.Runtime.Deploy`."
  @spec config(atom()) :: term()
  def config(key),
    do: Keyword.fetch!(Application.fetch_env!(:conductor, Conductor.Runtime.Deploy), key)
end
