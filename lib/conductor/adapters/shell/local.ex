defmodule Conductor.Adapters.Shell.Local do
  @moduledoc """
  The Shell module that runs on Conductor's own machine: `tmux` for the sessions, `git` for the clones, each found on
  the `PATH`. Each call passes its arguments as a list, with no shell, so no argument runs as a command.
  """

  @behaviour Conductor.Adapters.Shell

  @impl true
  @doc "True when `tmux` has a session named exactly `name`."
  @spec session?(String.t()) :: boolean()
  def session?(name), do: match?({:ok, _out}, tmux(["has-session", "-t", "=" <> name]))

  @impl true
  @doc """
  Clones `url` into `dir` (`git` makes the parent folders). A folder that holds a clone already stays as it is, so
  the Engineer's work in it is never lost.
  """
  @spec clone(String.t(), String.t()) :: :ok | {:error, term()}
  def clone(url, dir) do
    if File.dir?(Path.join(dir, ".git")) do
      :ok
    else
      with {:ok, _out} <- git(["clone", "--quiet", url, dir]), do: :ok
    end
  end

  @impl true
  @doc "Starts a detached `tmux` session named `name` in `dir`, which runs `command`."
  @spec start_session(String.t(), String.t(), String.t()) :: :ok | {:error, term()}
  def start_session(name, dir, command) do
    with {:ok, _out} <- tmux(["new-session", "-d", "-s", name, "-c", dir, command]),
         do: :ok
  end

  # The output of the program, or an error that names it, its exit code and its output.
  defp tmux(args), do: result("tmux", System.cmd("tmux", args, stderr_to_stdout: true))
  defp git(args), do: result("git", System.cmd("git", args, stderr_to_stdout: true))

  defp result(_program, {out, 0}), do: {:ok, out}
  defp result(program, {out, code}), do: {:error, {program, code, String.trim(out)}}
end
