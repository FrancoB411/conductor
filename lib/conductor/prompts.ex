defmodule Conductor.Prompts do
  @moduledoc """
  Reads the prompts that Conductor sends to a session (guides/architecture/modules.md, section 9;
  docs/decisions/0008-prompts-in-one-folder.md).

  Each prompt is one Markdown file in `priv/prompts/`, named by who gets it and when: `engineer/first.md` is the first
  prompt of an Engineer. A prompt holds named slots, such as `{{card}}`, and `fill/3` puts the caller's values in them.
  The module knows a fixed list of slots, and `check/1` fails on a file with a slot that is not in that list, so a test
  finds a wrong slot before a session gets it.

  The folder is `priv/prompts/` of the app, or the `folder` of `config :conductor, Conductor.Prompts` when it is set.
  """

  use Conductor.Boundaries.Declare, top_level?: true, deps: [{Conductor, :compile}], exports: []

  @slots ~w(card)a
  @slot ~r/\{\{(\w+)\}\}/

  @typedoc "The name of a slot that the module knows."
  @type slot :: :card

  @doc """
  The text of the prompt `name` (its path in the folder, with no `.md`), with each slot filled from `values`.

  Raises `ArgumentError` when the file holds a slot that `values` has no value for.
  """
  @spec fill(String.t(), [{slot(), String.t()}], Path.t()) :: String.t()
  def fill(name, values, folder \\ folder()) do
    path = Path.join(folder, name <> ".md")

    path
    |> File.read!()
    |> String.trim()
    |> then(&Regex.replace(@slot, &1, fn whole, slot -> value(values, slot, whole, path) end))
  end

  defp value(values, slot, whole, path) do
    case Enum.find(values, fn {key, _value} -> to_string(key) == slot end) do
      {_key, value} -> value
      nil -> raise ArgumentError, "#{path}: no value for the slot #{whole}"
    end
  end

  @doc "`:ok`, or `{:error, message}` that names each prompt file in `folder` and each slot of it that the module does not know."
  @spec check(Path.t()) :: :ok | {:error, String.t()}
  def check(folder \\ folder()) do
    known = Enum.map(@slots, &to_string/1)

    unknown =
      for path <- Path.wildcard(Path.join(folder, "**/*.md")),
          [whole, slot] <- Regex.scan(@slot, File.read!(path)),
          slot not in known,
          uniq: true,
          do: "#{Path.relative_to(path, folder)}: #{whole}"

    case unknown do
      [] -> :ok
      _ -> {:error, "prompt slots the prompt module does not know: #{Enum.join(unknown, ", ")}"}
    end
  end

  defp folder do
    :conductor
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get_lazy(:folder, fn -> Application.app_dir(:conductor, "priv/prompts") end)
  end
end
