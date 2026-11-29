defmodule Conductor.Adapters.Shell do
  @moduledoc """
  Connects to the operating system (guides/architecture/modules.md, section 7): the `tmux` session of each Engineer and
  the local Git clone it works in. The StartEngineer Command acts through it. A caller does not know how a function does
  its work, so a shell script can become Elixir code with no change to the callers.

  The config names the module in use (`config :conductor, :shell`): `Conductor.Adapters.Shell.Local`
  (`shell/local.ex`). The tests name the test Shell (`test/support/fake_shell.ex`), which records each clone and
  session.
  """

  @doc "True when a `tmux` session named `name` runs."
  @callback session?(name :: String.t()) :: boolean()

  @doc "Clones the Git repo at `url` into the folder `dir`."
  @callback clone(url :: String.t(), dir :: String.t()) :: :ok | {:error, term()}

  @doc "Starts a detached `tmux` session named `name` in the folder `dir`, which runs `command`."
  @callback start_session(name :: String.t(), dir :: String.t(), command :: String.t()) ::
              :ok | {:error, term()}

  @doc "True when the session `name` runs."
  @spec session?(String.t()) :: boolean()
  def session?(name), do: shell().session?(name)

  @doc "Clones `url` into `dir`."
  @spec clone(String.t(), String.t()) :: :ok | {:error, term()}
  def clone(url, dir), do: shell().clone(url, dir)

  @doc "Starts the session `name` in `dir` with `command`."
  @spec start_session(String.t(), String.t(), String.t()) :: :ok | {:error, term()}
  def start_session(name, dir, command), do: shell().start_session(name, dir, command)

  defp shell, do: Application.fetch_env!(:conductor, :shell)
end
