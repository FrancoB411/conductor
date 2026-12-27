defmodule Conductor.Core.Helpers.Prose do
  @moduledoc """
  Splits a Markdown text into its prose and its code, for the checks that read only one of them: the reply rules of
  `Conductor.Core.ReplyScan` and `Conductor.Core.DataActs`.
  """

  @doc ~S"""
  The prose of `text`, without its fenced code blocks and inline code; and the lines inside the fences. The function
  puts an empty line in the place of each line of a fenced block, so a line of the prose has the same number as in
  `text`. When a fence has no end, each line after it is code.

      iex> Conductor.Core.Helpers.Prose.split("Run `x` now:\n```\nmix test\n```\nDone.")
      {"Run  now:\n\n\n\nDone.", ["mix test"]}
  """
  @spec split(String.t()) :: {String.t(), [String.t()]}
  def split(text) do
    {prose, code} = lines(text)
    {no_inline_code(prose), Enum.map(code, fn {_language, line} -> line end)}
  end

  @doc ~S"""
  The lines inside the fences of `text` marked `gherkin`, without their inline code (conductor#596). The Story of a
  Card is such a fence, and its scenarios are prose for a reader.

      iex> Conductor.Core.Helpers.Prose.gherkin("Intro.\n```gherkin\nGiven a `x` Card\n```\n```sh\nls\n```")
      "Given a  Card"
  """
  @spec gherkin(String.t()) :: String.t()
  def gherkin(text) do
    {_prose, code} = lines(text)
    no_inline_code(for {"gherkin", line} <- code, do: line)
  end

  defp no_inline_code(lines),
    do: lines |> Enum.join("\n") |> String.replace(~r/`[^`\n]*`/, "")

  # The lines of the prose, and each line of the code with the language of its fence, both in the order of `text`.
  defp lines(text) do
    {prose, code, _fence} =
      text |> String.split("\n") |> Enum.reduce({[], [], nil}, &put_line/2)

    {Enum.reverse(prose), Enum.reverse(code)}
  end

  # Puts one line into the prose or the code, both newest first. A fence line is the start or the end of a block.
  # `fence` is the language of the open block, `""` for none named, and nil outside a block.
  defp put_line(line, {prose, code, fence}) do
    case {Regex.run(~r/^\s*(?:```+|~~~+)\s*([\w-]*)/, line), fence} do
      {[_mark, language], nil} -> {["" | prose], code, String.downcase(language)}
      {[_mark, _language], _open} -> {["" | prose], code, nil}
      {nil, nil} -> {[line | prose], code, nil}
      {nil, language} -> {["" | prose], [{language, line} | code], language}
    end
  end
end
