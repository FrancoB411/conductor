defmodule Conductor.Core.CodeReview.Checklist do
  @moduledoc """
  The closed checklist of a code review (conductor#165; guides/architecture/validation-and-review.md, section 5): one
  row for each Definition of Done line of the Card (`DOD n`), one for each scenario (`SCENARIO n`), one for each line
  of the Card's `### Rules It Keeps` (`KEEPS n`, conductor#260), and one for each guide rule of `@rules`
  (`RULE <guide>#<anchor>`) whose section its guide holds. The review drops every other row. Each row keeps its text: a
  Fail row must quote it word for word to block. The text of a `KEEPS` row is the Card's line itself, so its Fail
  quotes the Card's line.
  """

  alias Conductor.Core.CardSpec

  # The guide rules of the checklist, each read at master: `repo: "guides"` is dendral/guides, and `repo: :card` the
  # Card's own repo. A rule whose section its repo lacks is left out of the checklist.
  @rules [
    %{repo: "guides", path: "testing.md", anchor: "the-scenarios-are-the-acceptance-tests"},
    %{repo: "guides", path: "changing-code.md", anchor: "how-to-change-code"},
    %{
      repo: :card,
      path: "guides/architecture/changing-code.md",
      anchor: "how-conductor-keeps-the-code-simple"
    }
  ]

  # A Scenario line, with the lines after it up to the next Scenario line or the end of the gherkin fence.
  @scenario ~r/^[ \t]*Scenario(?: Outline)?:.*(?:\n(?![ \t]*(?:Scenario(?: Outline)?:|```)).*)*/m

  @typedoc "One row of the checklist: its key, such as `DOD 2`, and the text that a quote must come from."
  @type item :: %{key: String.t(), text: String.t()}

  @typedoc "A guide rule: the repo that holds its guide, the guide's path, and the anchor of its section."
  @type rule :: %{repo: String.t() | :card, path: String.t(), anchor: String.t()}

  @doc "The guide rules of the checklist."
  @spec rules() :: [rule()]
  def rules, do: @rules

  @doc "The key of the checklist row of `rule`: `RULE <path>#<anchor>`."
  @spec key(rule()) :: String.t()
  def key(%{path: path, anchor: anchor}), do: "RULE #{path}##{anchor}"

  @doc """
  The section of the Markdown `text` under the heading whose anchor is `anchor`, as Gitea makes an anchor: from the
  heading to the next heading of the same or a higher level. Nil when `text` has no such heading.
  """
  @spec section(String.t(), String.t()) :: String.t() | nil
  def section(text, anchor) do
    case text |> String.split("\n") |> Enum.drop_while(&(anchor(&1) != anchor)) do
      [] ->
        nil

      [heading | rest] ->
        body = Enum.take_while(rest, &below?(&1, level(heading)))
        [heading | body] |> Enum.join("\n") |> String.trim()
    end
  end

  # The anchor of a heading line, or nil for a line that is no heading.
  defp anchor(line) do
    case Regex.run(~r/^#+\s+(.+)$/, line) do
      [_line, title] ->
        title
        |> String.downcase()
        |> String.replace(~r/[^\w\s-]/u, "")
        |> String.trim()
        |> String.replace(~r/\s/, "-")

      nil ->
        nil
    end
  end

  defp level(line) do
    case Regex.run(~r/^(#+)\s/, line) do
      [_line, marks] -> String.length(marks)
      nil -> nil
    end
  end

  # True when `line` stays in a section whose heading has `level`: it is no heading, or a heading of a lower level.
  defp below?(line, level) do
    case level(line) do
      nil -> true
      other -> other > level
    end
  end

  @doc """
  The checklist of a Card with the text `spec`: each Definition of Done line, each scenario, each line of its Rules It
  Keeps, then each guide rule of `sections` (the text of each rule's section by its key, nil for a section its repo
  lacks).
  """
  @spec items(String.t(), %{String.t() => String.t() | nil}) :: [item()]
  def items(spec, sections) do
    numbered("DOD", dod_lines(spec)) ++
      numbered("SCENARIO", scenarios(spec)) ++
      numbered("KEEPS", CardSpec.keeps(spec)) ++
      for rule <- @rules,
          text = sections[key(rule)],
          is_binary(text),
          do: %{key: key(rule), text: text}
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
