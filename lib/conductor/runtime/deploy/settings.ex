defmodule Conductor.Runtime.Deploy.Settings do
  @moduledoc """
  Conductor's own settings for each Deploy (conductor#115): the values of `~/conductor/.env`, the copy of
  `.env.example` that the Owner fills in. `make start` reads the file with bash; each Deploy reads it here, so the copy
  that a Deploy starts gets the file as it is now, and an edit of the file reaches the next Deploy with no restart.

  A line is `NAME=value`, or `export NAME=value`. A pair of quotes around the value goes; a line that starts with `#`,
  and a name with an empty value, count as no setting, as `config/runtime.exs` counts them. The names that the Deploy
  sets for one copy (its port, its name, the commit) come on top, so the file never changes them.

  Bash and this reader agree on a plain value and on a quoted one. The `.env.example` header asks for no other form.
  """

  @line ~r/^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)\z/

  @doc """
  The env of a copy: the settings of the file `path`, with `copy_env` on top. With no file, `copy_env` alone.
  """
  @spec with_file(Path.t(), [{String.t(), String.t()}]) :: [{String.t(), String.t()}]
  # The path is the Deploy home's, from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def with_file(path, copy_env) do
    case File.read(path) do
      {:ok, text} -> text |> parse() |> Map.merge(Map.new(copy_env)) |> Enum.to_list()
      {:error, _} -> copy_env
    end
  end

  # The settings of the text of a `.env` file, as a map; the last line of a name wins, as in bash.
  defp parse(text) do
    text
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.flat_map(fn line ->
      case Regex.run(@line, line) do
        [_, name, value] -> [{name, unquote_value(String.trim(value))}]
        nil -> []
      end
    end)
    |> Map.new()
    |> Map.reject(fn {_name, value} -> value == "" end)
  end

  defp unquote_value(<<q, rest::binary>> = value) when q in [?", ?'] do
    if String.ends_with?(rest, <<q>>), do: String.slice(rest, 0..-2//1), else: value
  end

  defp unquote_value(value), do: value
end
