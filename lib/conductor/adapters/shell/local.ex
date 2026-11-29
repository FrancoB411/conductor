defmodule Conductor.Adapters.Shell.Local do
  @moduledoc """
  The Shell module that runs on Conductor's own machine: `tmux` for the sessions, `git` for the clones.

  Config (`config :conductor, Conductor.Adapters.Shell.Local`): `tmux`, the `tmux` program to run (default `"tmux"`).
  """

  @behaviour Conductor.Adapters.Shell

  @impl true
  @doc "True when `tmux` has a session named exactly `name`."
  @spec session?(String.t()) :: boolean()
  def session?(name), do: match?({:ok, _out}, run(tmux(), ["has-session", "-t", "=" <> name]))

  @impl true
  @doc """
  Clones `url` into `dir`, and makes the parent folder first. A folder that holds a clone already stays as it is, so
  the Engineer's work in it is never lost.
  """
  @spec clone(String.t(), String.t()) :: :ok | {:error, term()}
  def clone(url, dir) do
    if File.dir?(Path.join(dir, ".git")) do
      :ok
    else
      File.mkdir_p!(Path.dirname(dir))
      with {:ok, _out} <- run("git", ["clone", "--quiet", url, dir]), do: :ok
    end
  end

  @impl true
  @doc "Starts a detached `tmux` session named `name` in `dir`, which runs `command`."
  @spec start_session(String.t(), String.t(), String.t()) :: :ok | {:error, term()}
  def start_session(name, dir, command) do
    with {:ok, _out} <- run(tmux(), ["new-session", "-d", "-s", name, "-c", dir, command]),
         do: :ok
  end

  # The output of the program, or an error that names it, its exit code and its output.
  defp run(program, args) do
    case System.cmd(program, args, stderr_to_stdout: true) do
      {out, 0} -> {:ok, out}
      {out, code} -> {:error, {program, code, String.trim(out)}}
    end
  end

  defp tmux,
    do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.get(:tmux, "tmux")
end
