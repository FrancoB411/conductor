defmodule Conductor.Core.CodeReview do
  @moduledoc """
  Judges one code review of a Card's pull request, as pure functions (conductor#165;
  guides/architecture/validation-and-review.md, section 5). The ReviewCode Command calls it after its one call of the
  Reviewer. Its helpers hold the closed checklist (`CodeReview.Checklist`), the lines of the diff (`CodeReview.Diff`),
  the checks of the `ENFORCED` rows (`CodeReview.EnforcedRules`), the rows of the Reviewer's answer (`CodeReview.Answer`) and the
  comment with its marker (`CodeReview.Comment`).

  The review never loops, by design:

  1. **A closed checklist.** The review keeps only the rows of the checklist, and one Score row.
  2. **A Fail row blocks only with a citation that verifies.** Its quote is in the text of its own checklist row, word
     for word, and it names a line of the diff (`file:line`). A `ENFORCED` row names a file instead (conductor#260): a
     check file that its line names and that the diff does not hold. A line that says `checked by review:` names no check
     file, so its row never blocks. Any other Fail row is advice. A plain code check fails an `ENFORCED` row whose
     quoted Rule is in a Guide line that does not name its Check (`CodeReview.EnforcedRules`, conductor#287): its row
     names the Guide line and the text to add, and it needs no citation of the Reviewer. A RULE row of a guide section
     marked `(rated by review: ...)` never blocks (conductor#643). Its Fail shows as `Rated`. The comment records it
     in `rated`.
  3. **The blocking set can only shrink.** In each review after the first, a row blocks only when it blocked in the
     review before. So a later review never adds a blocking row.
  4. **A budget of fix tries.** The Engineer gets `@fix_tries` tries; when the review after the last try still blocks,
     the verdict is `stop`, and the Card waits for the Owner. Only a push spends a try (conductor#707): the round counts
     the reviewed commits, so one more review of the same commit keeps its round.

  The Score row is recorded with its reason; it does not gate the merge.
  """

  alias Conductor.Core.CodeReview.Answer
  alias Conductor.Core.CodeReview.Diff
  alias Conductor.Core.CodeReview.EnforcedRules
  alias Conductor.Core.Facts.CodeReview, as: Review
  alias Conductor.Core.Fingerprinter

  # The fix tries of the Engineer: at most three reviewed commits of a Card.
  @fix_tries 2

  @typedoc "One row of the review: the Reviewer's row, and whether it blocks the merge."
  @type row :: %{
          key: String.t(),
          result: String.t(),
          quote: String.t(),
          where: String.t(),
          reason: String.t(),
          blocks?: boolean()
        }

  @typedoc """
  The result of one review. A result with no `rated` has no rated miss. ReviewCode adds `spec`, the digest of the Card
  text that the review read (conductor#651).
  """
  @type result :: %{
          required(:rows) => [row()],
          required(:score) => {String.t(), String.t()},
          required(:round) => pos_integer(),
          required(:blocking) => [String.t()],
          optional(:rated) => [String.t()],
          optional(:spec) => String.t(),
          required(:verdict) => String.t()
        }

  @doc """
  The fingerprint of the inputs of one review: the Card spec and the pull request's own change (`own_change/1`), with
  no commit (conductor#590, conductor#651). The marker records it, and ReviewCode carries a pass to a newer commit with
  the same fingerprint. It leaves out the RULE rows of master: after a pass the blocking set is empty, and a later round
  can only shrink it, so a change of master's guides cannot change the verdict. It leaves out the prompt and the model:
  a change of them never samples a saved result again (docs/decisions/20261204205500-code-review-never-loops.md).
  """
  @spec inputs(keyword()) :: String.t()
  def inputs(parts), do: Fingerprinter.hash(["code-review", Map.new(parts)])

  @doc """
  The pull request's own change in `diff` (conductor#651): `diff` with no `index` line and no line numbers in a hunk
  header. An update of the branch from master gives new blob ids and new line numbers, and the same own change.
  """
  @spec own_change(String.t()) :: String.t()
  def own_change(diff) do
    diff
    |> String.split("\n")
    |> Enum.reject(&String.starts_with?(&1, "index "))
    |> Enum.map_join("\n", &hunk_header/1)
  end

  # A hunk header with no line numbers and no context text: both move when master adds lines above the change.
  defp hunk_header("@@ " <> _rest), do: "@@"
  defp hunk_header(line), do: line

  @doc """
  `result` with `spec`, the digest of `card_text`, the Card text that the review read (`Review.spec_digest/1`,
  conductor#651). The marker records it.
  """
  @spec with_spec(result(), String.t()) :: result()
  def with_spec(result, card_text), do: Map.put(result, :spec, Review.spec_digest(card_text))

  @doc """
  The part of `diff` that the Reviewer reads (conductor#285): every file part of `diff` unchanged, except each one
  under `test/cassettes/`, a recorded test answer. For each answer it leaves out, one line comes first instead, with
  its path and the count of its changed lines. A large recorded answer would push the prompt past the Reviewer's
  input size, and the Card's own tests replay the answers.
  """
  @spec reviewable_diff(String.t()) :: String.t()
  def reviewable_diff(diff) do
    {answers, code} =
      diff
      |> String.split(~r/^(?=diff --git )/m)
      |> Enum.split_with(&recorded_answer?/1)

    Enum.map_join(answers, &left_out/1) <> Enum.join(code)
  end

  @recorded_answer ~r{\Adiff --git a/test/cassettes/(\S+) b/}

  defp recorded_answer?(part), do: Regex.match?(@recorded_answer, part)

  defp left_out(part) do
    [_match, name] = Regex.run(@recorded_answer, part)

    # The changed lines are in the hunks: the header lines before the first `@@` are not counted.
    changed =
      part
      |> String.split("\n")
      |> Enum.drop_while(&(not String.starts_with?(&1, "@@")))
      |> Enum.count(&String.starts_with?(&1, ["+", "-"]))

    "A recorded test answer, left out of this review: test/cassettes/#{name} (#{changed} lines).\n"
  end

  @doc "True when an `ENFORCED` row of `items` quotes a Rule (conductor#287): only then does the review read the Guides."
  @spec reads_guides?([%{key: String.t(), text: String.t()}]) :: boolean()
  defdelegate reads_guides?(items), to: EnforcedRules, as: :any_rule?

  @doc """
  The Guides among `files`, each `{path, text}` of the Card's repo: each Markdown file under `guides/`. For `judge/5`
  at the commit of the pull request, and for the RULE rows of the checklist at master (conductor#300).
  """
  @spec guides([{String.t(), binary()}]) :: [EnforcedRules.guide()]
  defdelegate guides(files), to: EnforcedRules

  @doc """
  Judges the Reviewer's `answer` for `items`, the checklist, and `change`, the commit of the pull request and its diff,
  after the earlier reviews `history` of the Card, oldest first: the rows of the checklist, the Score, the round, the
  blocking rows and the verdict. In the first review every verified Fail row blocks; in each later review, only those
  that blocked in the review before. The round is the count of the commits of `history` and `change`.

  `guides` are the Guides of the Card's repo at the commit of the pull request, each `{path, text}` (conductor#287).
  The code check `EnforcedRules` fails an `ENFORCED` row whose quoted Rule is in a Guide line that does not name its Check:
  its row takes the place of the Reviewer's row of that key, and the code verifies it.
  """
  @spec judge(
          String.t(),
          [%{key: String.t(), text: String.t()}],
          %{
            required(:commit) => String.t(),
            required(:diff) => String.t(),
            optional(atom()) => term()
          },
          [Review.t()],
          [EnforcedRules.guide()]
        ) :: result()
  def judge(answer, items, %{commit: commit, diff: diff}, history, guides \\ []) do
    {score, rows, texts} = rows(answer, items)
    {rows, checked} = EnforcedRules.check(rows, items, guides)

    blocking =
      (verified(rows, texts, diff) ++ checked) |> blocking(Enum.at(history, -1))

    round = round(history, commit)

    %{
      rows: Enum.map(rows, &Map.put(&1, :blocks?, &1.key in blocking)),
      score: score,
      round: round,
      blocking: blocking,
      rated: rated(rows),
      verdict: verdict(blocking, round)
    }
  end

  # The count of the reviewed commits, with `commit`: only a push spends a fix try (conductor#707).
  defp round(history, commit),
    do: [commit | Enum.map(history, & &1.commit)] |> Enum.uniq() |> length()

  defp rated(rows), do: for(%{result: "Rated", key: key} <- rows, do: key)

  # `rows` with each Fail row of a rated item of `items` as `Rated` (conductor#643). No later step reads it as a Fail.
  defp rate(rows, items) do
    rated = for %{rated: true, key: key} <- items, do: key

    for row <- rows do
      if row.result == "Fail" and row.key in rated, do: %{row | result: "Rated"}, else: row
    end
  end

  # The Score of `answer` with its reason, and its rows of the checklist `items`, once each. Each row has a Pass, a Fail
  # or a Rated (`rate/2`). The third value gives the text of each item by its key.
  defp rows(answer, items) do
    texts = Map.new(items, &{&1.key, &1.text})
    {score, rows} = answer |> Answer.rows() |> Enum.split_with(&(&1.key == "SCORE"))
    rows = Enum.uniq_by(rows, & &1.key)

    rows =
      for row <- rows, Map.has_key?(texts, row.key), row.result in ["Pass", "Fail"], do: row

    {score(score), rate(rows, items), texts}
  end

  # The keys of the Fail rows whose quote is in the text of their own checklist row and whose Where verifies.
  defp verified(rows, texts, diff) do
    lines = Diff.lines(diff)
    files = Diff.files(diff)

    for %{result: "Fail", key: key, quote: quote, where: where} <- rows,
        squeeze(quote) != "",
        String.contains?(squeeze(texts[key]), squeeze(quote)),
        cited?(key, texts[key], where, lines, files),
        do: key
  end

  # A `ENFORCED` row names a check file of its line that the diff lacks; any other row names a line of the diff.
  defp cited?("ENFORCED " <> _n, text, where, _lines, files),
    do: EnforcedRules.cited?(text, where, files)

  defp cited?(_key, _text, where, lines, _files), do: where in lines

  defp squeeze(text), do: text |> String.replace(~r/\s+/, " ") |> String.trim()

  defp blocking(fails, nil), do: fails
  defp blocking(fails, %Review{blocking: before}), do: Enum.filter(fails, &(&1 in before))

  defp verdict([], _round), do: "pass"
  defp verdict(_blocking, round) when round > @fix_tries, do: "stop"
  defp verdict(_blocking, _round), do: "fail"

  defp score([%{result: score, reason: reason} | _rest]), do: {score, reason}
  defp score([]), do: {"none", "The Reviewer gave no Score row."}
end
