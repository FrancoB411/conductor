defmodule Conductor.PromptText do
  @moduledoc """
  Finds prompt text in the modules of `lib/` (conductor#34; docs/decisions/0008-prompts-in-one-folder.md, item 5).

  The check reads the source of each module and fails on two kinds of string:

  1. A string of 20 or more characters that is part of the text of a prompt file in `priv/prompts/`.
  2. A sentence, a string with a space, in a list that holds `"claude"` or `"send-keys"`: the arguments of a call that
     sends text to a session.

  The check cannot know every prompt. A new prompt written in the code with words of its own, sent by a call other
  than `claude` or `tmux send-keys`, passes it.
  """

  @min_length 20
  @senders ["claude", "send-keys"]

  @doc "`:ok`, or `{:error, message}` that names each module under `lib` that holds prompt text."
  @spec check(Path.t(), Path.t()) :: :ok | {:error, String.t()}
  def check(lib, prompts) do
    pieces = prompt_pieces(prompts)

    case for path <- Path.wildcard(Path.join(lib, "**/*.ex")),
             holds_prompt?(path, pieces),
             do: name(path) do
      [] ->
        :ok

      modules ->
        {:error, "prompt text in lib/, move it to priv/prompts/: #{Enum.join(modules, ", ")}"}
    end
  end

  # The text of each prompt file, cut at its slots, with its spaces made single.
  defp prompt_pieces(prompts) do
    for path <- Path.wildcard(Path.join(prompts, "**/*.md")),
        piece <- String.split(File.read!(path), ~r/\{\{\w+\}\}/),
        do: squeeze(piece)
  end

  defp holds_prompt?(path, pieces) do
    {_ast, found?} =
      path
      |> File.read!()
      |> Code.string_to_quoted!()
      |> Macro.prewalk(false, fn node, found? -> {node, found? or prompt_node?(node, pieces)} end)

    found?
  end

  defp prompt_node?(text, pieces) when is_binary(text) do
    text = squeeze(text)
    String.length(text) >= @min_length and Enum.any?(pieces, &String.contains?(&1, text))
  end

  defp prompt_node?(list, _pieces) when is_list(list) do
    Enum.any?(list, &(&1 in @senders)) and Enum.any?(list, &sentence?/1)
  end

  defp prompt_node?(_node, _pieces), do: false

  defp sentence?(text) when is_binary(text), do: String.contains?(text, " ")
  defp sentence?({:<<>>, _meta, parts}), do: Enum.any?(parts, &sentence?/1)
  defp sentence?(_node), do: false

  defp squeeze(text), do: text |> String.split() |> Enum.join(" ")

  # The module of the file (one module for each file, PHOENIX.md), and the file.
  defp name(path) do
    case Regex.run(~r/defmodule\s+([\w.]+)/, File.read!(path)) do
      [_all, module] -> "#{module} (#{path})"
      nil -> path
    end
  end
end
