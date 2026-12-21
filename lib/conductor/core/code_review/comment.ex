defmodule Conductor.Core.CodeReview.Comment do
  @moduledoc """
  The comment that records one code review on the Card (conductor#165): a sentence for the Engineer, the rows, the Score
  with its reason, and the marker that the GitHost Sensor reads back as the Card's `CodeReview` Fact:
  `<!-- code-review commit=<commit> inputs=<fingerprint> round=<n> blocking=<keys> verdict=<pass|fail|stop> -->`.
  A review with a Fail of a rated RULE row adds ` rated=<keys>` after the verdict (conductor#643). Each such row shows
  as `Rated` and never blocks. A reader counts it from the marker.
  A review that ran for a request to run `CodeReviewPassed` again ends its marker with ` again=<time>`, the time of that
  request, so the review answers the request (conductor#473). A carried pass (`carried/3`, conductor#590) has the
  marker and no rows. Conductor writes each comment once and never edits it
  (guides/architecture/card-lifecycle.md, section 5).
  """

  alias Conductor.Core.Facts.CodeReview, as: Review
  alias Conductor.Core.Facts.ReviewScores

  @marker ~r/<!-- code-review commit=(\S+) inputs=(\S+) round=(\d+) blocking=(.*?) verdict=(\w+)(?: rated=(.*?))?(?: again=(\S+))? -->/

  # The Score row of the table: `| SCORE | <score> |  |  |  | <reason> |`.
  @score_row ~r/^\| SCORE \| (\d+) \|[^|]*\|[^|]*\|[^|]*\| (.*) \|$/m

  @doc """
  The comment of `result`, the review of `commit` with the inputs `inputs`; `again` is the time of the request to run
  `CodeReviewPassed` again that the review answers, or nil.
  """
  @spec text(Conductor.Core.CodeReview.result(), String.t(), String.t(), String.t() | nil) ::
          String.t()
  def text(result, commit, inputs, again \\ nil) do
    {score, reason} = result.score
    rated = Map.get(result, :rated, [])

    rows =
      for row <- result.rows,
          do: cells([row.key, row.result, row.quote, row.where, kind(row), row.reason])

    """
    #{headline(result, commit)}

    | Row | Result | Quote | Where | Blocks | Reason |
    | --- | --- | --- | --- | --- | --- |
    #{Enum.join(rows ++ [cells(["SCORE", score, "", "", "", reason])], "\n")}

    A Fail row blocks only when its row is on the checklist and its quote is in that row's text word for word. It must also name a line of the diff. In a later round, a row blocks only when it blocked in the round before. Every other Fail row is advice. A Rated row missed a guide rule marked rated by review: the review records it and never blocks for it.#{rated_line(rated)}

    <!-- code-review commit=#{commit} inputs=#{inputs} round=#{result.round} blocking=#{Enum.join(result.blocking, ",")} verdict=#{result.verdict}#{marker_rated(rated)}#{again(again)} -->
    """
  end

  @doc """
  The comment of a pass that `review` gave and that carries to `commit` (conductor#590): `commit` has the same
  `inputs` as `review`, the fingerprint of the Card spec, the RULE rows and the diff, so the Reviewer reads nothing new.
  It has no rows and no Score row, so the Score list counts each review once. Its marker keeps the round of `review`.
  """
  @spec carried(Review.t(), String.t(), String.t()) :: String.t()
  def carried(%Review{commit: from, round: round, verdict: "pass"}, commit, inputs) do
    """
    Conductor's code review of commit #{commit}: Pass, carried from commit #{from}. The diff, the Card spec and the RULE rows are those of that review, so the Reviewer got no call.

    <!-- code-review commit=#{commit} inputs=#{inputs} round=#{round} blocking= verdict=pass -->
    """
  end

  defp marker_rated([]), do: ""
  defp marker_rated(keys), do: " rated=" <> Enum.join(keys, ",")

  defp rated_line([]), do: ""
  defp rated_line(keys), do: " Rated rows: " <> Enum.join(keys, ", ") <> "."

  defp again(nil), do: ""
  defp again(at), do: " again=" <> at

  defp kind(%{result: "Fail", blocks?: true}), do: "blocks"
  defp kind(%{result: "Fail"}), do: "advice"
  defp kind(_row), do: ""

  defp cells(values),
    do: "| " <> Enum.map_join(values, " | ", &String.replace(&1, "|", "/")) <> " |"

  defp headline(%{verdict: verdict, round: round, blocking: blocking}, commit) do
    "Conductor's code review of commit #{commit}, round #{round}: " <>
      case verdict do
        "pass" ->
          "Pass. No row blocks the merge."

        "fail" ->
          "Fail. These rows block the merge: #{Enum.join(blocking, ", ")}. The Engineer fixes them and pushes."

        "stop" ->
          "Stop. These rows still block: #{Enum.join(blocking, ", ")}. The fix tries are spent, so the Card waits for the Owner."
      end
  end

  @doc """
  The reviews that the markers of `comments` record, oldest first. Each comment is a text that Conductor wrote on the
  Card, and a comment with no marker counts for nothing.
  """
  @spec reviews(String.t(), [String.t()]) :: [Review.t()]
  def reviews(card, comments) do
    for comment <- comments,
        [_marker, commit, inputs, round, blocking, verdict | rest] <-
          Regex.scan(@marker, comment),
        [rated, again] = Enum.take(rest ++ ["", nil], 2),
        do: %Review{
          card: card,
          commit: commit,
          inputs: inputs,
          round: String.to_integer(round),
          blocking: String.split(blocking, ",", trim: true),
          verdict: verdict,
          again: if(again in [nil, ""], do: nil, else: again),
          rated: String.split(rated, ",", trim: true)
        }
  end

  @doc """
  The Score row of each review that the markers of `comments` record, oldest first (conductor#210): the commit, the
  round, the Score from 1 to 10 and its reason. A review whose Score is not a number from 1 to 10, such as `none`,
  gives no row.
  """
  @spec scores([String.t()]) :: [ReviewScores.score()]
  def scores(comments) do
    for comment <- comments,
        [_marker, commit, _inputs, round, _blocking, _verdict | _again] <-
          Regex.scan(@marker, comment),
        [_row, score, reason] <- [Regex.run(@score_row, comment)],
        String.to_integer(score) in 1..10,
        do: %{
          commit: commit,
          round: String.to_integer(round),
          score: String.to_integer(score),
          reason: String.trim(reason)
        }
  end
end
