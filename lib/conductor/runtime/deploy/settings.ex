defmodule Conductor.Runtime.Deploy.Settings do
  @moduledoc """
  Conductor's own settings (conductor#115): the values of `~/conductor/.env`, the copy of `.env.example` that the Owner
  fills in. `make start` reads the file with bash. Each copy reads it again at its boot (`config/runtime.exs`), so a
  copy gets the settings of the file as it is now, whoever starts it: `make start`, a Deploy of this code, or a Deploy
  of an older copy that never read the file. So an edit of the file reaches the next Deploy with no restart.

  A line is `NAME=value`, or `export NAME=value`. A pair of quotes around the value goes; a line that starts with `#`,
  and a name with an empty value, count as no setting, as `config/runtime.exs` counts them. The file sets each name
  above the env of the copy, as the bash of `make start` does, except the names that make one copy differ from the
  other (`@copy_names`): the starter of the copy sets those.

  Bash and this reader agree on a plain value and on a quoted one. The `.env.example` header asks for no other form.
  """

  @line ~r/^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)\z/

  # The names that `make start` and each Deploy set for one copy: its name, its port and the commit of a standby.
  @copy_names ~w(CONDUCTOR_COPY CONDUCTOR_STANDBY PORT)

  @doc """
  Puts the settings of the file `path` into the env of this OS process, besides the names of the copy. With no file,
  it changes nothing.
  """
  @spec load(Path.t()) :: :ok
  def load(path), do: path |> read() |> Map.drop(@copy_names) |> System.put_env()

  # The settings of the file `path`, as a map: `%{}` with no file.
  # The path is the Conductor home's, from config/runtime.exs, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp read(path) do
    case File.read(path) do
      {:ok, text} -> parse(text)
      {:error, _} -> %{}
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
