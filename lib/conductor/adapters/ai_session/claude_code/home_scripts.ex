defmodule Conductor.Adapters.AISession.ClaudeCode.HomeScripts do
  @moduledoc """
  Writes the programs of a Card's home before each start of its Engineer (`ClaudeCode.CardHome`): the scripts of the
  session in `~/.hooks/` (`ClaudeCode.Hook`), and the shims `mix` and `make` in `~/.local/bin/`, first on the
  Engineer's PATH, which run each `mix` and `make` call with its share of the workstation (`ClaudeCode.HeavyRun`,
  conductor#456). The Card's user writes each one itself, mode 755 (`ClaudeCode.CardFiles`).

  **Bound:** three scripts and two shims of a few KB in each Card's home (guides/architecture/capacity.md).

  **Remover:** the removal of the Card's user with its home, at the Stop of the Engineer.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardFiles
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.HeavyRun
  alias Conductor.Adapters.AISession.ClaudeCode.Hook

  @doc """
  Writes the scripts and the shims into the home of the user of `card`. `script` gives the path of a script of the
  home by its file name, and `token_file` is the Engineer's token file, which the shims send to the API, by `config`.
  Stops at the first write that fails.
  """
  @spec write(String.t(), (String.t() -> Path.t()), Path.t(), keyword()) :: :ok | {:error, term()}
  def write(card, script, token_file, config) do
    home = CardUser.home(card)
    scripts = for file <- Hook.scripts(), do: {script.(file), {:file, Hook.source(file)}}

    shims =
      for program <- HeavyRun.programs(),
          do:
            {HeavyRun.shim(home, program),
             HeavyRun.text(program, home, script.("heavy_run.sh"), token_file, config)}

    Enum.reduce_while(scripts ++ shims, :ok, fn {path, data}, :ok ->
      case CardFiles.put(card, path, data, 0o755) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end
end
