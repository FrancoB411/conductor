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
    {prose, code, _in_fence} =
      text |> String.split("\n") |> Enum.reduce({[], [], false}, &put_line/2)

    prose = prose |> Enum.reverse() |> Enum.join("\n")
    {String.replace(prose, ~r/`[^`\n]*`/, ""), Enum.reverse(code)}
  end

  # Puts one line into the prose or the code, both newest first. A fence line is the start or the end of a block.
  defp put_line(line, {prose, code, in_fence}) do
    cond do
      line =~ ~r/^\s*(```|~~~)/ -> {["" | prose], code, not in_fence}
      in_fence -> {["" | prose], [line | code], in_fence}
      true -> {[line | prose], code, in_fence}
    end
  end
end
