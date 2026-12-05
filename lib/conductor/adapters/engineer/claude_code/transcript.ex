defmodule Conductor.Adapters.Engineer.ClaudeCode.Transcript do
  @moduledoc """
  The token count of an Engineer session of Claude Code, from its transcripts (conductor#117). No hook of Claude Code
  carries token counts, so the API reads them here when the session ends.

  Claude Code writes the transcripts of a folder to `<projects>/<name>`, where `<name>` is the folder's path with each
  character that is not a letter or a digit as `-`, and a hash after the first 200 characters of a longer name
  (the JavaScript hash `h * 31 + unit` of the path, in base 36). It writes one `<session id>.jsonl` file for each session and each
  `/clear`, and one file for each subagent under `<session id>/subagents/`. Each line is one JSON entry. An entry of
  `"type": "assistant"` holds the `usage` of one reply of the model, under `message.usage`. An older Claude Code wrote
  one entry for each content block of a reply, each with the same usage, so the count takes each reply once, by its
  message id and request id.

  The count reads each `.jsonl` file of the folder that changed since the start of the session, the subagents' too. A
  file of an older session of the same clone changed before the start, so it does not count.

  Gap: the calls that Claude Code makes for itself, such as the title of a session, write no assistant entry, so they
  do not count.
  """

  @typedoc "The tokens of a session: fresh input, input written to the cache, output, and input read from the cache."
  @type tokens :: %{
          input: non_neg_integer(),
          cache_write: non_neg_integer(),
          output: non_neg_integer(),
          cache_read: non_neg_integer()
        }

  @zero %{input: 0, cache_write: 0, output: 0, cache_read: 0}

  # The longest folder name that Claude Code writes in full.
  @max_name 200

  @doc """
  The tokens of the session that Claude Code ran in folder `dir` since `since` (Unix seconds), from the transcripts in
  `projects`. A folder with no transcript gives zero tokens; a file that cannot be read gives `{:error, reason}`.
  """
  @spec token_use(Path.t(), Path.t(), integer()) :: {:ok, tokens()} | {:error, term()}
  def token_use(projects, dir, since) do
    projects
    |> Path.join(folder_name(Path.expand(dir)))
    |> Path.join("**/*.jsonl")
    |> Path.wildcard()
    |> Enum.reduce_while({:ok, %{}}, fn file, {:ok, replies} ->
      case read(file, since) do
        {:ok, found} -> {:cont, {:ok, Map.merge(replies, found)}}
        {:error, reason} -> {:halt, {:error, {file, reason}}}
      end
    end)
    |> case do
      {:ok, replies} -> {:ok, replies |> Map.values() |> Enum.reduce(@zero, &add/2)}
      error -> error
    end
  end

  # The name of the transcript folder of the folder `path`, as Claude Code names it: each UTF-16 unit that is not an
  # ASCII letter or digit as `-`. A name of over 200 characters keeps its first 200, then `-` and a hash of `path`: the
  # 32-bit hash `h * 31 + unit` of JavaScript, its absolute value in base 36.
  defp folder_name(path) do
    units = for <<unit::16 <- :unicode.characters_to_binary(path, :utf8, :utf16)>>, do: unit
    name = for unit <- units, into: "", do: if(alnum?(unit), do: <<unit>>, else: "-")

    if byte_size(name) <= @max_name,
      do: name,
      else: binary_part(name, 0, @max_name) <> "-" <> hash(units)
  end

  defp alnum?(unit), do: unit in ?a..?z or unit in ?A..?Z or unit in ?0..?9

  defp hash(units) do
    units
    |> Enum.reduce(0, fn unit, hash -> int32(hash * 31 + unit) end)
    |> abs()
    |> :erlang.integer_to_binary(36)
    |> String.downcase()
  end

  # A JavaScript `| 0`: the low 32 bits, as a signed integer.
  defp int32(n) do
    low = :erlang.band(n, 0xFFFFFFFF)
    if low >= 0x80000000, do: low - 0x100000000, else: low
  end

  # The usage of each reply in `file`, by its message id and request id; none when the file changed before `since`.
  defp read(file, since) do
    with {:ok, stat} <- File.stat(file, time: :posix) do
      if stat.mtime >= since, do: replies(file), else: {:ok, %{}}
    end
  end

  # A transcript holds a few MB, 13 MB for a long session, so the file is read whole.
  # The caller builds `file` from Claude Code's projects folder and the clone of the token's Card, never from the
  # request. Sobelow flags each `File` call with a path that is not a fixed string, and cannot see this, so the skip
  # names this read only.
  # sobelow_skip ["Traversal.FileModule"]
  defp replies(file) do
    with {:ok, text} <- File.read(file) do
      {:ok,
       text
       |> :binary.split("\n", [:global])
       |> Enum.filter(&String.contains?(&1, ~s("assistant")))
       |> Enum.flat_map(&reply/1)
       |> Map.new()}
    end
  end

  # The usage of one assistant entry, by its message id and request id; none for any other line.
  defp reply(line) do
    case Jason.decode(line) do
      {:ok, %{"type" => "assistant", "message" => %{"usage" => %{} = usage} = message} = entry} ->
        [{{message["id"], entry["requestId"]}, usage}]

      _other ->
        []
    end
  end

  defp add(usage, sum),
    do: %{
      input: sum.input + count(usage["input_tokens"]),
      cache_write: sum.cache_write + count(usage["cache_creation_input_tokens"]),
      output: sum.output + count(usage["output_tokens"]),
      cache_read: sum.cache_read + count(usage["cache_read_input_tokens"])
    }

  defp count(n) when is_integer(n) and n >= 0, do: n
  defp count(_none), do: 0
end
