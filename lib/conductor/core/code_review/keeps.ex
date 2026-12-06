defmodule Conductor.Core.CodeReview.Keeps do
  @moduledoc """
  The checks of the `KEEPS` rows of a code review: one row for each line of the Card's `### Rules It Keeps`
  (guides/architecture/validation-and-review.md, section 5).

  1. **The check file** (conductor#260). A Fail row of the Reviewer blocks only when it names a check file of its line
     that the diff lacks (`cited?/3`). A line that says `kept by review:` names no check file, so its row never blocks.
  2. **The Guide line** (conductor#287). A line of the Card's `### Rules It Keeps` names its Rule in double quotes. When a Guide line holds that
  quoted text, the Guide line must name the Check that keeps the Rule, the same way as the Card's line: each check file
  of the Card's line, or `kept by review:`. So a reader of the Guide sees which Rules have a Check, and the gap check of
  conductor#260 (`test/architecture/guides_name_existing_checks_test.exs`) covers them all.

  It is a plain code check, not the Reviewer's judgment: the same Guides always give the same rows. A line of Rules It
  Keeps with no quoted Rule, or whose Rule is in no Guide, gives no row; the review checks it as before.

  Pure functions: the caller reads the Guides, each `{path, text}` at the commit of the pull request.
  """

  alias Conductor.Core.CardSpec

  # The quoted Rule of a line of Rules It Keeps: straight or curly double quotes, with three words at least, so that a
  # short quoted word does not match a Guide line by chance.
  @quoted ~r/["“]([^"”]+)["”]/u
  @min_words 3

  @kept_by_review ~r/kept by review:/i

  @typedoc "A Guide: its path from the root of the repo, and its text."
  @type guide :: {String.t(), String.t()}

  # The quoted Rule of `line`, a line of a Card's Rules It Keeps: the first text in double quotes with three words at
  # least, with its white space squeezed, or nil.
  defp rule(line) do
    @quoted
    |> Regex.scan(line, capture: :all_but_first)
    |> List.flatten()
    |> Enum.map(&squeeze/1)
    |> Enum.find(&(length(String.split(&1, " ")) >= @min_words))
  end

  # Each line of `guides` that holds `rule`, word for word up to white space, as `{"path:line", text}`, in order.
  defp lines(rule, guides) do
    for {path, text} <- guides,
        {line, n} <- text |> String.split("\n") |> Enum.with_index(1),
        String.contains?(squeeze(line), rule),
        do: {"#{path}:#{n}", line}
  end

  # The fault of `line`, a line of a Card's Rules It Keeps, in `guides`: nil when `line` quotes no Rule or names no
  # Check, when its Rule is in no Guide line, or when each Guide line of its Rule names the Check of `line`. Otherwise
  # the first Guide line that does not, with the text to add to its end.
  defp fault(line, guides) do
    with rule when is_binary(rule) <- rule(line),
         true <- names_check?(line, line),
         {where, _text} <- Enum.find(lines(rule, guides), &(not names_check?(elem(&1, 1), line))) do
      %{rule: rule, where: where, add: kept_by(line)}
    else
      _none -> nil
    end
  end

  @doc """
  `rows`, the Reviewer's rows of a review, with the rows of the code check for `items`, the checklist, in `guides`: one
  Fail row for each `KEEPS` item with a fault, in place of the Reviewer's row of its key, or after the rows when the
  Reviewer gave none. Its quote is the Rule, its Where the Guide line, and its reason the exact text to add. Also the
  keys of those rows: the code verified them, so they need no citation.
  """
  @spec check([map()], [%{key: String.t(), text: String.t()}], [guide()]) ::
          {[map()], [String.t()]}
  def check(rows, items, guides) do
    faults = Map.new(faults(items, guides), &{&1.key, &1})
    keys = MapSet.new(rows, & &1.key)

    {Enum.map(rows, &Map.get(faults, &1.key, &1)) ++
       for({key, row} <- Enum.sort(faults), not MapSet.member?(keys, key), do: row),
     Map.keys(faults)}
  end

  @doc "The Guides among `files`, each `{path, text}` of a repo: each Markdown file under `guides/`."
  @spec guides([{String.t(), binary()}]) :: [guide()]
  def guides(files),
    do:
      for(
        {"guides/" <> _rest = path, text} <- files,
        String.ends_with?(path, ".md"),
        do: {path, text}
      )

  # One Fail row for each `KEEPS` item of `items` with a fault in `guides`, in order.
  defp faults(items, guides) do
    for %{key: "KEEPS " <> _n = key, text: text} <- items,
        fault = fault(text, guides),
        do: %{
          key: key,
          result: "Fail",
          quote: fault.rule,
          where: fault.where,
          reason:
            "The Guide line #{fault.where} holds this Rule but does not name its Check. " <>
              "Add `#{fault.add}` to the end of #{fault.where}, as the Card's line names it."
        }
  end

  @doc """
  True when `where`, the Where of a Fail row of the Reviewer for the line `text`, names a check file of that line that
  `files`, the files of the diff, lack.
  """
  @spec cited?(String.t(), String.t(), MapSet.t(String.t())) :: boolean()
  def cited?(text, where, files), do: where in CardSpec.check_files(text) and where not in files

  @doc "True when some line of `items` that `KEEPS` rows check quotes a Rule: only then does the review read the Guides."
  @spec any_rule?([%{key: String.t(), text: String.t()}]) :: boolean()
  def any_rule?(items),
    do: Enum.any?(items, &(String.starts_with?(&1.key, "KEEPS ") and rule(&1.text) != nil))

  # A Guide line names the Check of `card_line` when it says `kept by review:`, or names each check file of it.
  defp names_check?(guide_line, card_line) do
    Regex.match?(@kept_by_review, guide_line) or
      (CardSpec.check_files(card_line) != [] and
         CardSpec.check_files(card_line) -- CardSpec.check_files(guide_line) == [])
  end

  # The text that the Guide line of the Rule of `card_line` ends with: the same `kept by` as the Card's line.
  defp kept_by(card_line) do
    case CardSpec.check_files(card_line) do
      [] ->
        [_match, reason] = Regex.run(~r/kept by review:\s*(.*?)\.?\s*$/i, card_line)
        "(kept by review: #{reason})"

      files ->
        "(kept by " <> Enum.map_join(files, ", ", &"`#{&1}`") <> ")"
    end
  end

  defp squeeze(text), do: text |> String.replace(~r/\s+/, " ") |> String.trim()
end
