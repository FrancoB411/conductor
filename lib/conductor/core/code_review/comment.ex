defmodule Conductor.Core.CodeReview.Comment do
  @moduledoc """
  The comment that records one code review on the Card (conductor#165): a sentence for the Engineer, the rows, the Score
  with its reason, and the marker that the GitHost Sensor reads back as the Card's `CodeReview` Fact:
  `<!-- code-review commit=<commit> inputs=<fingerprint> spec=<digest> round=<n> blocking=<keys> verdict=<pass|fail|stop> -->`.
  `spec` is the digest of the Card text that the review read (conductor#651); a marker written before has none.
  A review with a Fail of a rated RULE row adds ` rated=<keys>` after the verdict (conductor#643). Each such row shows
  as `Rated` and never blocks. A reader counts it from the marker.
  A review that ran for a request to run `CodeReviewPassed` again ends its marker with ` again=<key>`: the time of a
  person's request, or the digest of the changed Card text (conductor#707). So the review answers the request
  (conductor#473). A carried pass (`carried/3`, conductor#590) has the
  marker and no rows, and keeps the `spec` of the pass. Conductor writes each comment once and never edits it
  (guides/architecture/card-lifecycle.md, section 5).
  """

  alias Conductor.Core.Facts.CodeReview, as: Review
  alias Conductor.Core.Facts.ReviewScores

  @marker ~r/<!-- code-review commit=(\S+) inputs=(\S+)(?: spec=(\S+))? round=(\d+) blocking=(.*?) verdict=(\w+)(?: rated=(.*?))?(?: again=(\S+))? -->/

  # The Score row of the table: `| SCORE | <score> |  |  |  | <reason> |`.
  @score_row ~r/^\| SCORE \| (\d+) \|[^|]*\|[^|]*\|[^|]*\| (.*) \|$/m

  @doc """
  The comment of `result`, the review of `commit` with the inputs `inputs`; `again` is the key of the request to run
  `CodeReviewPassed` again that the review answers, or nil. A `result` with a `spec`, the digest of the Card text that
  the review read, records it in the marker.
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

    A Fail row blocks only when its row is on the checklist and its quote is in that row's text word for word. It must also name a line of the diff. After the first review, a row blocks only when it blocked in the review before. Every other Fail row is advice. A Rated row missed a guide rule marked rated by review: the review records it and never blocks for it.#{rated_line(rated)}

    <!-- code-review commit=#{commit} inputs=#{inputs}#{spec(result[:spec])} round=#{result.round} blocking=#{Enum.join(result.blocking, ",")} verdict=#{result.verdict}#{marker_rated(rated)}#{again(again)} -->
    """
  end

  @doc """
  The comment of a pass that `review` gave and that carries to `commit` (conductor#590): `commit` has the same
  `inputs` as `review`, the fingerprint of the Card spec and the pull request's own change, so the Reviewer reads
  nothing new. It has no rows and no Score row, so the Score list counts each review once. Its marker keeps the round
  and the `spec` of `review`.
  """
  @spec carried(Review.t(), String.t(), String.t()) :: String.t()
  def carried(%Review{commit: from, round: round, verdict: "pass", spec: digest}, commit, inputs) do
    """
    Conductor's code review of commit #{commit}: Pass, carried from commit #{from}. The Card spec and the pull request's own change are those of that review, so the Reviewer got no call.

    <!-- code-review commit=#{commit} inputs=#{inputs}#{spec(digest)} round=#{round} blocking= verdict=pass -->
    """
  end

  defp marker_rated([]), do: ""
  defp marker_rated(keys), do: " rated=" <> Enum.join(keys, ",")

  defp rated_line([]), do: ""
  defp rated_line(keys), do: " Rated rows: " <> Enum.join(keys, ", ") <> "."

  # A field of the marker that it holds, or nil: Regex.scan gives "" for a field in the middle that it lacks, and no
  # value for one at its end.
  defp present(value) when value in [nil, ""], do: nil
  defp present(value), do: value

  defp spec(nil), do: ""
  defp spec(digest), do: " spec=" <> digest

  defp again(nil), do: ""
  defp again(at), do: " again=" <> at

  defp kind(%{result: "Fail", blocks?: true}), do: "blocks"
  defp kind(%{result: "Fail"}), do: "advice"
  defp kind(_row), do: ""

  # A cell can quote the Card or the diff, so it holds no `|` and no start of a marker: Conductor signs the comment, and
  # only the marker of the review itself may count (conductor#760).
  defp cells(values), do: "| " <> Enum.map_join(values, " | ", &cell/1) <> " |"

  defp cell(value),
    do: value |> String.replace("|", "/") |> String.replace("<!--", "&lt;!--")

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
        [_marker | fields] <- Regex.scan(@marker, comment),
        do: review(card, fields)
  end

  @doc """
  The newest review that the markers of `comments` record, or nil, with `specs`: the digest of each Card text that a
  review of its commit read (conductor#707).
  """
  @spec newest(String.t(), [String.t()]) :: Review.t() | nil
  def newest(card, comments) do
    reviews = reviews(card, comments)

    with %Review{commit: commit} = newest <- List.last(reviews) do
      specs = for %{commit: ^commit, spec: spec} when is_binary(spec) <- reviews, do: spec
      %{newest | specs: Enum.uniq(specs)}
    end
  end

  # The review of the fields of one marker. Regex.scan leaves out the optional fields at its end that it lacks.
  defp review(card, [commit, inputs, spec, round, blocking, verdict | rest]) do
    [rated, again] = Enum.take(rest ++ ["", nil], 2)

    %Review{
      card: card,
      commit: commit,
      inputs: inputs,
      spec: present(spec),
      round: String.to_integer(round),
      blocking: String.split(blocking, ",", trim: true),
      verdict: verdict,
      again: present(again),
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
        [_marker, commit, _inputs, _spec, round, _blocking, _verdict | _again] <-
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
