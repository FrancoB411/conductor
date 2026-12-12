defmodule Conductor.Adapters.AISession.ClaudeCode.HeavyRun do
  @moduledoc """
  The shims `mix` and `make` of each Engineer (conductor#456; guides/architecture/capacity.md, "The Engineers share
  the cores"). Each start of an Engineer writes them into `~/.local/bin` of its Card's Linux user
  (`ClaudeCode.CardHome`), first on its PATH (`ClaudeCode.CardUser`). Each shim runs the script
  `priv/adapters/claude_code/heavy_run.sh`, copied to `~/.hooks/` (`ClaudeCode.Hook`), with the name of its program, its
  own path, the slot folder `heavy_dir` of the config, the Engineer's token file and the API addresses. The script reads
  the share from the API at each run, sets ERL_FLAGS, takes a slot of a heavy run with `flock`, and runs the real
  program.

  **Bound:** two shims of a few hundred bytes in each Card's home; in the slot folder, one empty file for each slot, at
  most the 20 of the largest Setting (guides/architecture/capacity.md).

  **Remover:** the removal of the Card's user with its home removes the shims. The slot files stay, as each run uses
  them again.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.Hook

  @programs ["mix", "make"]

  @doc "The programs that each Engineer runs through a shim: `mix` and `make`."
  @spec programs() :: [String.t()]
  def programs, do: @programs

  @doc "The shim of `program` in the home `home`: `~/.local/bin/<program>`."
  @spec shim(Path.t(), String.t()) :: Path.t()
  def shim(home, program) when program in @programs, do: Path.join([home, ".local/bin", program])

  @doc """
  The text of the shim of `program` in `home`: it runs the script `script` with the token file `token_file`, by
  `config`.
  """
  @spec text(String.t(), Path.t(), Path.t(), Path.t(), keyword()) :: String.t()
  def text(program, home, script, token_file, config) do
    args =
      [script, program, shim(home, program), Keyword.fetch!(config, :heavy_dir), token_file] ++
        Hook.api_args(config) ++ ["--"]

    """
    #!/bin/sh
    # Written by Conductor at each start of the Engineer (conductor#456): the share of the workstation of each run.
    exec #{Enum.map_join(args, " ", &quote_arg/1)} "$@"
    """
  end

  # Each part in single quotes, since the paths come from config.
  defp quote_arg(text), do: "'" <> String.replace(text, "'", ~S('\'')) <> "'"
end
