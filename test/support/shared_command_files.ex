defmodule Conductor.SharedCommandFiles do
  @moduledoc """
  The shared Command files check (guides/architecture/modules.md, section 3; conductor#249): a new Command is one new
  file in `lib/conductor/commands/`. The four files that list or run the Commands derive each Command from that folder
  when they compile, so none of them names a single Command, by its name or by its module. The check fails on each
  name or module that one of them holds, and names the file.

  `test/architecture/shared_command_files_test.exs` runs it on this clone.
  """

  # The files that a new Command edited before conductor#249.
  @shared [
    "lib/conductor/core/command_names.ex",
    "lib/conductor/runtime/command_modules.ex",
    "lib/conductor/commands_modules.ex",
    "lib/conductor/runtime/oban_unique_job.ex"
  ]

  @doc "The shared Command files, each with its source."
  @spec shared() :: [{String.t(), String.t()}]
  def shared, do: for(file <- @shared, do: {file, File.read!(file)})

  @doc "The name of each Command of `lib/conductor/commands/`, from its file name."
  @spec names() :: [String.t()]
  def names,
    do: for(file <- Path.wildcard("lib/conductor/commands/*.ex"), do: Path.basename(file, ".ex"))

  @doc """
  `:ok`, or `{:error, message}` that names each file of `files` that holds a Command name or Command module of `names`.
  """
  @spec check([{String.t(), String.t()}], [String.t()]) :: :ok | {:error, String.t()}
  def check(files \\ shared(), names \\ names()) do
    found =
      for {file, source} <- files,
          name <- names,
          word <- [name, Macro.camelize(name)],
          Regex.match?(~r/\b#{word}\b/, source),
          do: "#{file}: #{word}"

    case found do
      [] -> :ok
      found -> {:error, "These shared files name a single Command:\n" <> Enum.join(found, "\n")}
    end
  end
end
