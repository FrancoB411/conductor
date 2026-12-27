defmodule Conductor.Adapters.AISession.ClaudeCode.Transcript do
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

  The transcripts of an Engineer are in the home of its Card's Linux user, which Conductor cannot open (conductor#107):
  that user finds the files and prints them, and the count reads what it prints.

  Gap: the calls that Claude Code makes for itself, such as the title of a session, write no assistant entry, so they
  do not count.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser

  @typedoc "The tokens of a session: fresh input, input written to the cache, output, and input read from the cache."
  @type tokens :: %{
          input: non_neg_integer(),
          cache_write: non_neg_integer(),
          output: non_neg_integer(),
          cache_read: non_neg_integer()
        }

  @zero %{input: 0, cache_write: 0, output: 0, cache_read: 0}

  # The command of a Card's Linux user that prints each line of each transcript of the folder $1 that changed at or
  # after the Unix second $2: `find -newermt` takes the files changed after its time. `awk 1` ends each line.
  @print ~S[test -d "$1" || exit 0; find "$1" -name '*.jsonl' -type f -newermt "@$(($2 - 1))" -exec awk 1 {} +]

  # The longest folder name that Claude Code writes in full.
  @max_name 200

  @doc """
  The tokens of the session that Claude Code ran in folder `dir` since `since` (Unix seconds), from the transcripts in
  `projects`, which `user` reads. A folder with no transcript gives zero tokens; a file that cannot be
  read gives `{:error, reason}`.
  """
  @spec token_use(Path.t(), Path.t(), integer(), SessionUser.t()) ::
          {:ok, tokens()} | {:error, term()}
  def token_use(projects, dir, since, {:card, _card} = user) do
    folder = Path.join(projects, folder_name(Path.expand(dir)))

    with {:ok, text} <- SessionUser.run(user, {:sh, ["-c", @print, "sh", folder, "#{since}"]}),
         do: {:ok, text |> replies_of() |> Map.values() |> Enum.reduce(@zero, &add/2)}
  end

  def token_use(projects, dir, since, :conductor) do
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

  @doc """
  The prompts of the session that Claude Code ran in folder `dir`, with their times in Unix seconds, from `since` (Unix
  seconds) on, from the transcripts in `projects`, which Conductor's own user reads (conductor#94). It reads the
  session files of the folder that changed since `since`, never a subagent's.

  A prompt is an entry of `"type": "user"` whose content is text, with no tool result, that is no meta entry, no
  summary of a compact and no line of a subagent (`isSidechain`). It keeps no other text: no tool output and no file
  text, so it reads no secret that a tool printed. It decides no sender: `Conductor.Core.EngineerState.from/2` names
  the sender of each prompt (conductor#524). A file that cannot be read gives `{:error, reason}`; a folder with no
  transcript gives none.
  """
  @spec prompts(Path.t(), Path.t(), integer()) ::
          {:ok, [%{at: integer(), text: String.t()}]} | {:error, term()}
  def prompts(projects, dir, since), do: texts(projects, dir, since, "user")

  @doc """
  The text replies of the session that Claude Code ran in folder `dir`, with their times in Unix seconds, from `since`
  (Unix seconds) on, from the same files as `prompts/3` (conductor#596).

  A reply is the text of an entry of `"type": "assistant"`. An entry with only a thought or a tool call has no text. A
  line of a subagent is no reply. A line whose model is `<synthetic>`, such as an error of the API, is no reply either:
  Claude Code wrote it, not the session.
  """
  @spec replies(Path.t(), Path.t(), integer()) ::
          {:ok, [%{at: integer(), text: String.t()}]} | {:error, term()}
  def replies(projects, dir, since), do: texts(projects, dir, since, "assistant")

  # The text of each entry of the type `type` in the session files of the folder, from `since` on, the oldest first.
  defp texts(projects, dir, since, type) do
    projects
    |> Path.expand()
    |> Path.join(folder_name(Path.expand(dir)))
    |> Path.join("*.jsonl")
    |> Path.wildcard()
    |> Enum.reduce_while({:ok, []}, fn file, {:ok, lines} ->
      case texts_in(file, since, type) do
        {:ok, found} -> {:cont, {:ok, lines ++ found}}
        {:error, reason} -> {:halt, {:error, {file, reason}}}
      end
    end)
    |> case do
      {:ok, lines} -> {:ok, Enum.sort_by(lines, & &1.at)}
      error -> error
    end
  end

  # The texts in `file` from `since` on; none when Claude Code last wrote the file before `since`.
  # sobelow_skip ["Traversal.FileModule"]
  defp texts_in(file, since, type) do
    with {:ok, %{mtime: mtime}} when mtime >= since <- File.stat(file, time: :posix),
         {:ok, text} <- File.read(file) do
      {:ok, text_lines(text, since, type)}
    else
      {:ok, _changed_before} -> {:ok, []}
      error -> error
    end
  end

  defp text_lines(text, since, type) do
    for line <- :binary.split(text, "\n", [:global]),
        String.contains?(line, ~s("#{type}")),
        found = text_line(line, type),
        found != nil,
        found.at >= since,
        do: found
  end

  # The text of one entry of the type `type`, with its time, or nil.
  defp text_line(line, type) do
    with {:ok,
          %{"type" => ^type, "timestamp" => stamp, "message" => %{"content" => content} = message} =
            entry} <- Jason.decode(line),
         false <- Enum.any?(~w(isMeta isSidechain isCompactSummary), &(entry[&1] == true)),
         false <- message["model"] == "<synthetic>",
         text when is_binary(text) <- text(type, content),
         {:ok, at, _offset} <- DateTime.from_iso8601(stamp) do
      %{at: DateTime.to_unix(at), text: text}
    else
      _no_text -> nil
    end
  end

  # The text of a reply: its text blocks, without its thoughts and its tool calls; nil with no text block.
  defp text("assistant", blocks) when is_list(blocks),
    do: blank(Enum.join(for(%{"type" => "text", "text" => text} <- blocks, do: text), "\n"))

  # The text of a prompt: a string, or text blocks with no tool result; nil for any other content.
  defp text("user", content) when is_binary(content), do: content

  defp text("user", blocks) when is_list(blocks) do
    if Enum.all?(blocks, &match?(%{"type" => type} when type in ["text", "image"], &1)),
      do: blocks |> Enum.map_join("\n", &Map.get(&1, "text", "")) |> blank()
  end

  defp text(_type, _content), do: nil

  defp blank(text), do: if(String.trim(text) == "", do: nil, else: text)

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
    with {:ok, text} <- File.read(file), do: {:ok, replies_of(text)}
  end

  # The usage of each reply in the lines of `text`, by its message id and request id.
  defp replies_of(text) do
    text
    |> :binary.split("\n", [:global])
    |> Enum.filter(&String.contains?(&1, ~s("assistant")))
    |> Enum.flat_map(&reply/1)
    |> Map.new()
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
