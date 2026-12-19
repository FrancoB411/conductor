defmodule Conductor.Prompts do
  @moduledoc """
  Reads the prompts that Conductor sends to a session (guides/architecture/modules.md, section 9;
  docs/decisions/0008-prompts-in-one-folder.md).

  Each prompt is one Markdown file in `priv/prompts/`, named by who gets it and when: `engineer/first.md` is the first
  prompt of an Engineer. A prompt holds named slots, such as `{{card}}`, and `fill/2` puts the caller's values in them.
  The module knows a fixed list of slots, and `fill/2` refuses a file with a slot that is not in that list. A test fills
  each prompt file (test/support/prompt_slots.ex), so the test finds a wrong slot before a session gets it.

  The folder is `priv/prompts/` of the app, or the `folder` of `config :conductor, Conductor.Prompts` when it is set.
  """

  use Conductor.Boundaries.Declare, top_level?: true, deps: [{Conductor, :compile}], exports: []

  @slots ~w(card number commit spec checklist diff checks models tools sections comment reason enforced_rules epic feature runner handoff folder fingerprint time count items guide first file)a
  @slot ~r/\{\{(\w+)\}\}/
  # A prompt name is lower-case words, split by `/`: it has no `..` and no leading `/`, so it stays in the folder.
  @name ~r/\A[a-z0-9_]+(\/[a-z0-9_]+)*\z/

  @typedoc "The name of a slot that the module knows."
  @type slot ::
          :card
          | :number
          | :commit
          | :spec
          | :checklist
          | :diff
          | :checks
          | :models
          | :tools
          | :sections
          | :comment
          | :reason
          | :enforced_rules
          | :epic
          | :feature
          | :runner
          | :handoff
          | :folder
          | :fingerprint
          | :time
          | :count
          | :items
          | :guide
          | :first
          | :file

  @doc """
  The text of the prompt `name` (its path in the folder, with no `.md`), with each slot filled from `values`.

  Raises `ArgumentError` when `name` is not a prompt name, such as `engineer/first`, when the file holds a slot that the
  module does not know, or when the file holds a slot that `values` has no value for.
  """
  @spec fill(String.t(), [{slot(), String.t()}]) :: String.t()
  def fill(name, values) do
    text = folder() |> read!(name) |> String.trim()
    known = Enum.map(@slots, &to_string/1)

    case for [whole, slot] <- Regex.scan(@slot, text), slot not in known, uniq: true, do: whole do
      [] ->
        Regex.replace(@slot, text, fn whole, slot -> value(values, slot, whole, name) end)

      unknown ->
        raise ArgumentError,
              "#{name}.md: slots that Conductor does not fill: #{Enum.join(unknown, ", ")}"
    end
  end

  defp value(values, slot, whole, name) do
    case Enum.find(values, fn {key, _value} -> to_string(key) == slot end) do
      {_key, value} -> value
      nil -> raise ArgumentError, "#{name}.md: no value for the slot #{whole}"
    end
  end

  # The only file read of the module. It builds the path from a prompt name only: lower-case words split by `/`, which
  # `Path.safe_relative/2` keeps inside `folder`. Any other name, such as `../x` or `/etc/passwd`, raises. Sobelow flags
  # each `File.read!` with a path that is not a fixed string, and cannot see this check, so the skip names this read only.
  # sobelow_skip ["Traversal.FileModule"]
  defp read!(folder, name) do
    with true <- Regex.match?(@name, name),
         {:ok, file} <- Path.safe_relative(name <> ".md", folder) do
      File.read!(Path.join(folder, file))
    else
      _not_a_name -> raise ArgumentError, "#{inspect(name)} is not a prompt name"
    end
  end

  defp folder do
    :conductor
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get_lazy(:folder, fn -> Application.app_dir(:conductor, "priv/prompts") end)
  end
end
