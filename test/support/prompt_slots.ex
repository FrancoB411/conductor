defmodule Conductor.PromptSlots do
  @moduledoc """
  Finds the prompt files in `priv/prompts/` that hold a slot that Conductor does not fill (conductor#34;
  docs/decisions/0008-prompts-in-one-folder.md, item 3).

  The check fills each prompt file with `Conductor.Prompts.fill/3`, with a value for each slot of the file.
  `Conductor.Prompts` refuses a slot that is not on its list, so the check uses the list of `lib/` and holds no copy of
  it. Only tests call this check, so it lives in `test/support/`, not in `lib/` (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Prompts],
    exports: []

  alias Conductor.Prompts

  @slot ~r/\{\{(\w+)\}\}/

  @doc "`:ok`, or `{:error, message}` that names each prompt file in `folder` and each slot of it that Conductor does not fill."
  @spec check(Path.t()) :: :ok | {:error, String.t()}
  def check(folder \\ "priv/prompts") do
    errors =
      for path <- Enum.sort(Path.wildcard(Path.join(folder, "**/*.md"))),
          error = fill_error(path, folder),
          do: error

    case errors do
      [] -> :ok
      _ -> {:error, Enum.join(errors, "; ")}
    end
  end

  defp fill_error(path, folder) do
    name = path |> Path.relative_to(folder) |> Path.rootname()

    # The slot names come from the prompt files of the repo or of a test, never from outside input.
    values =
      for [_whole, slot] <- Regex.scan(@slot, File.read!(path)), do: {String.to_atom(slot), "x"}

    Prompts.fill(name, values, folder)
    nil
  rescue
    error in ArgumentError -> Exception.message(error)
  end
end
