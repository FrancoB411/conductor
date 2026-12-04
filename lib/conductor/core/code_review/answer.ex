defmodule Conductor.Core.CodeReview.Answer do
  @moduledoc """
  Reads the Reviewer's answer (conductor#165): the rows of its Markdown table, `| Row | Result | Quote | Where | Reason |`,
  and its Score row, `| SCORE | <1 to 10> | | | <reason> |`. It keeps every row as the Reviewer wrote it;
  `Conductor.Core.CodeReview` judges them.
  """

  @typedoc "One row of the answer."
  @type row :: %{
          key: String.t(),
          result: String.t(),
          quote: String.t(),
          where: String.t(),
          reason: String.t()
        }

  @doc "The rows of the Markdown table of `answer`, but its header and its rule line, in order."
  @spec rows(String.t()) :: [row()]
  def rows(answer) do
    for "|" <> _rest = line <- answer |> String.split("\n") |> Enum.map(&String.trim/1),
        [key, result | rest] <- [cells(line)],
        key not in ["Row", ""],
        not String.starts_with?(key, "---"),
        do: row(key, result, rest ++ ["", ""])
  end

  defp cells(line),
    do: line |> String.split("|") |> Enum.slice(1..-2//1) |> Enum.map(&String.trim/1)

  defp row(key, result, [quote, where | reason]),
    do: %{
      key: key,
      result: result,
      quote: quote |> String.trim("\"") |> String.trim("`"),
      where: where,
      reason: reason |> Enum.reject(&(&1 == "")) |> Enum.join(" ")
    }
end
