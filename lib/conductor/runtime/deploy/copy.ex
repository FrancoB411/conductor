defmodule Conductor.Runtime.Deploy.Copy do
  @moduledoc """
  The two copies of Conductor, Blue and Green (guides/architecture/ui-and-operations.md, section 4). Each copy is a
  git worktree of `<home>/repo` in its own folder, `<home>/blue` and `<home>/green`, with its own web port: Blue
  4011, Green 4012. The home, `~/conductor`, also holds the lock folder, the database and the Deploy files.

  **Bound:** the home holds at most 7 Deploy files (guides/architecture/capacity.md): the build log, the old build log
  and the smoke result of each copy, and the failed-commit file. After 1,000 Deploys it holds these 7 files. A copy
  that a Deploy started adds its output to its build log while it runs, and the log rotates at `log_bytes` (10 MB): the
  full log becomes the old build log. Build output over `log_bytes` keeps only its last `log_bytes`. So the two logs of
  a copy hold at most 20 MB, and the logs of both copies 40 MB, after any uptime.

  **Remover:** each Deploy writes its files new, and deletes the old build log of its copy. A Deploy that passes
  deletes the failed-commit file, which holds at most about 4 KB (`error_chars` of the error and of the log tail).

  The values come from `config :conductor, Conductor.Runtime.Deploy`. A copy of Conductor started with
  `CONDUCTOR_COPY=blue` or `green` is that copy; a copy started with neither (the tests, a PR preview, production on
  Coolify) is no copy, takes no lock and deploys nothing.
  """

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Settings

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

  @doc "The web port of `copy`."
  @spec port(t()) :: pos_integer()
  def port(copy), do: Map.fetch!(config(:ports), copy)

  @doc """
  The env of a copy that a Deploy starts: the settings of Conductor's own `<home>/.env`, which the Owner writes from
  `.env.example`, with the names of `copy_env` on top (conductor#115, `Deploy.Settings`).
  """
  @spec with_settings([{String.t(), String.t()}]) :: [{String.t(), String.t()}]
  def with_settings(copy_env), do: Settings.with_file(file(".env"), copy_env)

  @doc "The lock file: the copy that holds it with `flock` does the work."
  @spec lock_file() :: Path.t()
  def lock_file, do: file("lock/conductor.lock")

  @doc """
  The build log of `copy`. A Deploy writes it new; the copy that the Deploy starts adds its output to it, and it rotates
  at `log_bytes` to `old_build_log/1`.
  """
  @spec build_log(t()) :: Path.t()
  def build_log(copy), do: file("build-#{copy}.log")

  @doc "The old build log of `copy`: the full build log that the last rotation moved. A Deploy deletes it."
  @spec old_build_log(t()) :: Path.t()
  def old_build_log(copy), do: copy |> build_log() |> Shell.rotated()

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
