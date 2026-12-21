defmodule Conductor.Core.CodeReview.Checklist do
  @moduledoc """
  The closed checklist of a code review (conductor#165; guides/architecture/validation-and-review.md, section 5).
  It has one row for each Definition of Done line of the Card (`DOD n`) and one for each scenario (`SCENARIO n`).
  It has one row for each line of the Card's `### Enforced Rules` (`ENFORCED n`, conductor#260).
  It has one row for each guide section that holds a line `(checked by review: ...)` or `(rated by review: ...)`.
  A guide row has the key `RULE <guide>#<anchor>` (conductor#300 and conductor#643). The review drops every other row.
  Each row keeps its text: a Fail row must quote it word for word to block. The text of an `ENFORCED` row is the
  Card's line itself, so its Fail quotes the Card's line.
  """

  alias Conductor.Core.CardSpec

  # A Scenario line, with the lines after it up to the next Scenario line or the end of the gherkin fence.
  @scenario ~r/^[ \t]*Scenario(?: Outline)?:.*(?:\n(?![ \t]*(?:Scenario(?: Outline)?:|```)).*)*/m

  @typedoc """
  One row of the checklist: its key, such as `DOD 2`, and the text that a quote must come from. A RULE row of a rated
  section carries `rated: true` (conductor#643): its Fail never blocks.
  """
  @type item :: %{
          required(:key) => String.t(),
          required(:text) => String.t(),
          optional(:rated) => true
        }

  @typedoc "A guide: its path in its repo, such as `testing.md`, and its Markdown text."
  @type guide :: {String.t(), String.t()}

  @doc ~S"""
  The RULE rows of `guides`, in order (conductor#300). Each section that holds a line with `(checked by review:` or
  `(rated by review:` gives one row. The row has the key `RULE <path>#<anchor>` and the section's text.
  The section of a line is the one under the nearest heading above it. A line inside a code fence makes no row. A line
  before the first heading and a mark in backticks make no row either. A section whose own marks all say
  `(rated by review:` gives a row with `rated: true` (conductor#643). A section with a checked mark of its own stays
  checked.

      iex> Conductor.Core.CodeReview.Checklist.rules([{"a.md", "# A\n\n## Rule\n\nDo it.\n(checked by review: why)\n"}])
      [%{key: "RULE a.md#rule", text: "## Rule\n\nDo it.\n(checked by review: why)"}]
  """
  @spec rules([guide()]) :: [item()]
  def rules(guides) do
    rows =
      for {path, text} <- guides,
          {anchor, marks} <- marked_anchors(text),
          do: rated(%{key: "RULE #{path}##{anchor}", text: section(text, anchor)}, marks)

    Enum.uniq_by(rows, & &1.key)
  end

  # A row whose own mark lines are all rated marks carries `rated: true`.
  defp rated(row, marks) do
    if Enum.all?(marks, &CardSpec.rated_mark?/1), do: Map.put(row, :rated, true), else: row
  end

  # Each section of `text` that holds a checked or rated by review line, in order, as `{anchor, mark lines}`. The mark
  # lines are those under its own heading, not those of a lower heading.
  defp marked_anchors(text) do
    pairs = marks(text)
    lines = Enum.group_by(pairs, &elem(&1, 0), &elem(&1, 1))
    for anchor <- pairs |> Enum.map(&elem(&1, 0)) |> Enum.uniq(), do: {anchor, lines[anchor]}
  end

  # Each mark line of `text` with the anchor of the heading above it, in order.
  defp marks(text) do
    text
    |> lines()
    |> Enum.map_reduce(nil, fn
      {line, nil, false}, anchor ->
        {if(anchor && CardSpec.review_mark?(line), do: {anchor, line}), anchor}

      {line, _level, false}, _anchor ->
        {nil, anchor(line)}

      {_line, nil, true}, anchor ->
        {nil, anchor}
    end)
    |> elem(0)
    |> Enum.reject(&is_nil/1)
  end

  # Each line of `text` as `{line, level, fenced}`: the level of a heading, nil for a line that is no heading, and true
  # for a line of a code fence, which is never a heading.
  defp lines(text) do
    text
    |> String.split("\n")
    |> Enum.map_reduce(false, fn line, fenced ->
      cond do
        String.starts_with?(String.trim_leading(line), "```") -> {{line, nil, true}, not fenced}
        fenced -> {{line, nil, true}, fenced}
        true -> {{line, level(line), false}, fenced}
      end
    end)
    |> elem(0)
  end

  @doc ~S"""
  The section of the Markdown `text` under the heading whose anchor is `anchor`, as Gitea makes an anchor: from the
  heading to the next heading of the same or a higher level. A line of a code fence is never a heading. Nil when no
  heading has the anchor. The start text of each session cuts a section of a guide with it too (conductor#595).

      iex> Conductor.Core.CodeReview.Checklist.section("# A\n\n## Know the Why\n\nWhy.\n\n## Next\n\nNo.", "know-the-why")
      "## Know the Why\n\nWhy."

      iex> Conductor.Core.CodeReview.Checklist.section("# A\n\nNo heading.", "know-the-why")
      nil
  """
  @spec section(String.t(), String.t()) :: String.t() | nil
  def section(text, anchor) do
    case text |> lines() |> Enum.drop_while(&(not heading?(&1, anchor))) do
      [{heading, level, _fenced} | rest] ->
        body = for {line, _level, _fenced} <- Enum.take_while(rest, &below?(&1, level)), do: line
        [heading | body] |> Enum.join("\n") |> String.trim()

      [] ->
        nil
    end
  end

  defp heading?({line, level, _fenced}, anchor), do: level != nil and anchor(line) == anchor

  # The anchor of a heading line.
  defp anchor(line) do
    [_line, title] = Regex.run(~r/^#+\s+(.+)$/, line)

    title
    |> String.downcase()
    |> String.replace(~r/[^\w\s-]/u, "")
    |> String.trim()
    |> String.replace(~r/\s/, "-")
  end

  defp level(line) do
    case Regex.run(~r/^(#+)\s+\S/, line) do
      [_line, marks] -> String.length(marks)
      nil -> nil
    end
  end

  # True when the line stays in a section whose heading has `level`: it is no heading, or a heading of a lower level.
  defp below?({_line, nil, _fenced}, _level), do: true
  defp below?({_line, other, _fenced}, level), do: other > level

  @doc """
  The checklist of a Card with the text `spec`: each Definition of Done line, each scenario, each line of its Enforced
  Rules, then the RULE rows `rules` (`rules/1`).
  """
  @spec items(String.t(), [item()]) :: [item()]
  def items(spec, rules) do
    numbered("DOD", dod_lines(spec)) ++
      numbered("SCENARIO", scenarios(spec)) ++
      numbered("ENFORCED", CardSpec.enforced_rules(spec)) ++
      rules
  end

  defp numbered(kind, texts),
    do: for({text, n} <- Enum.with_index(texts, 1), do: %{key: "#{kind} #{n}", text: text})

  # The bullet lines under the Definition of Done heading of the Card (`### Success Criteria`).
  defp dod_lines(spec) do
    spec
    |> String.split("\n")
    |> Enum.drop_while(
      &(not Regex.match?(~r/^###\s+(Success Criteria|Definition of Done)\s*$/, &1))
    )
    |> Enum.drop(1)
    |> Enum.take_while(&(not String.starts_with?(&1, "### ")))
    |> Enum.flat_map(&(Regex.run(~r/^\s*[-*]\s+(.+)$/, &1, capture: :all_but_first) || []))
    |> Enum.map(&String.trim/1)
  end

  # Each scenario of the Card: its Scenario line and its steps, each line trimmed.
  defp scenarios(spec) do
    for [block] <- Regex.scan(@scenario, spec) do
      block
      |> String.split("\n")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("\n")
    end
  end

  @doc "The checklist as the Reviewer reads it: each key, then its text."
  @spec text([item()]) :: String.t()
  def text(items), do: Enum.map_join(items, "\n\n", &"#{&1.key}:\n#{&1.text}")
end
