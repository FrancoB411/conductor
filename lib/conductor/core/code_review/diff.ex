defmodule Conductor.Core.CodeReview.Diff do
  @moduledoc """
  Reads the diff of a pull request for the code review (conductor#165): the lines of the new side that it shows. A Fail
  row of the review blocks only when it names one of them, as `file:line`.
  """

  @doc "Each line of the new side of `diff` that the diff shows, added or unchanged, as `file:line`."
  @spec lines(String.t()) :: MapSet.t(String.t())
  def lines(diff) do
    diff
    |> String.split("\n")
    |> Enum.reduce({MapSet.new(), nil, 0}, &line/2)
    |> elem(0)
  end

  # The fold keeps the lines found, the file of the hunk (nil for a deleted file) and the number of the next new line.
  defp line("+++ /dev/null", {lines, _file, _n}), do: {lines, nil, 0}

  defp line("+++ " <> path, {lines, _file, _n}),
    do: {lines, String.replace_prefix(path, "b/", ""), 0}

  defp line("--- " <> _path, acc), do: acc

  defp line("@@" <> _rest = line, {lines, file, n}) do
    case Regex.run(~r/^@@ -\d+(?:,\d+)? \+(\d+)/, line) do
      [_hunk, start] -> {lines, file, String.to_integer(start)}
      nil -> {lines, file, n}
    end
  end

  defp line(<<sign, _rest::binary>>, {lines, file, n})
       when is_binary(file) and n > 0 and sign in [?+, ?\s],
       do: {MapSet.put(lines, "#{file}:#{n}"), file, n + 1}

  defp line(_line, acc), do: acc
end
