defmodule Conductor.Core.CardSpec do
  @moduledoc """
  The syntactic rules of a Card's spec (guides/architecture/validation-and-review.md, section 2; conductor#199). The
  `SpecValid` Check passes a Card whose text breaks no rule, and the `spec-invalid` Stop names each rule it breaks.

  The rules:

  1. **The required sections.** The text has each section heading that the card-writing guide of dendral/guides
     requires and that the Cards of Conductor hold: `### Now We Can` (or `### What It Removes`, for a cleanup Card),
     `### Why It Matters`, `### Story`, `### Success Criteria`, `### Audit` (conductor#500), `### Enforced Rules`
     (conductor#260), `### Implementation Plan` and `### Out of Scope`. A heading inside a code fence is no section.
  2. **A well-formed Story.** The Story section holds a `gherkin` code block. Gherkin, the parser that Cabbage reads
     the feature tests with, reads it, so a Story that passes is a feature file that Cabbage reads. It has a `Feature:`
     line and a Scenario, and each Scenario has a Given, a When and a Then step. The Background's steps count in each
     Scenario, and an `And` or a `But` step counts as the step before it.
  3. **The Reuse answers** (conductor#500). The `### Audit` section holds a line that starts with `Reuse:`, after a
     list bullet and bold marks, such as `- **Reuse:** None: ...`. A line inside a code fence does not count. This rule
     checks only that the answers exist: the code review judges them.

  It reads the lines of `### Enforced Rules` too (`enforced_rules/1`, conductor#260): the Engineer's first prompt lists
  them as tasks, and the code review checks each of them (`ENFORCED n`). `check_files/1` reads the check files that a
  line names, the same way for a Card and for a guide. `by_review?/1`, `review_mark?/1` and `review_reason/1` read the
  marker `checked by review:` of a rule that no code can check. They read its second form `rated by review:` too. A
  miss of a rated rule never blocks a Card (`rated_mark?/1`, conductor#643). `Conductor.Core.Epic` checks an Epic's
  Feature by rule 2 too (`gherkin_problems/2`), and finds its section with `section/2` (conductor#201).

  Pure functions: the same text always gives the same result.
  """

  # Each required section: the headings that its problem names, and the headings of which one is enough.
  @sections [
    {["Now We Can", "What It Removes"], ["Now We Can", "What It Removes"]},
    {["Why It Matters"], ["Why It Matters"]},
    {["Story"], ["Story"]},
    {["Success Criteria"], ["Success Criteria"]},
    {["Audit"], ["Audit"]},
    {["Enforced Rules"], ["Enforced Rules"]},
    {["Implementation Plan"], ["Implementation Plan"]},
    {["Out of Scope"], ["Out of Scope"]}
  ]

  @steps ["Given", "When", "Then"]

  # The Reuse line of the Audit (rule 3): `Reuse:` at the start of a line, after a list bullet and bold marks.
  @reuse ~r/^\s*(?:[-*+]\s+)?(?:\*\*|__)?Reuse(?:\*\*|__)?:/m

  # A check file: a path in backticks under one of the folders that hold checks, with a file extension.
  @check_file ~r/`((?:test|credo|scripts)\/[\w.\/-]*\.\w+)`/

  # The marker of a rule that no code can check (card-writing-guide.md, `### Enforced Rules`). Its second form marks a
  # rule that the code review rates and that never blocks (conductor#643). Each reader of the marker calls this module.
  @by_review "(?:checked|rated) by review:"
  @checked_by_review Regex.compile!(@by_review, "i")
  # The marker as a guide line writes it, in parentheses. A marker in backticks only names the marker.
  @review_mark Regex.compile!("(?<!`)\\(" <> @by_review, "i")
  @rated_mark ~r/(?<!`)\(rated by review:/i
  # The marker and its reason, up to the end of the line, with no last period.
  @review_reason Regex.compile!(@by_review <> "\\s*(.*?)\\.?\\s*$", "i")

  @doc ~S'''
  The rules that `body`, the text of a Card, breaks, one line each, in the order of the rules: [] when it breaks none.

      iex> Conductor.Core.CardSpec.problems("### Now We Can\nAll.")
      ["no section ### Why It Matters", "no section ### Story", "no section ### Success Criteria",
       "no section ### Audit", "no section ### Enforced Rules", "no section ### Implementation Plan",
       "no section ### Out of Scope"]
      iex> Conductor.Core.CardSpec.problems("### Story\n```gherkin\nFeature: F\n  Scenario: S\n    Given a\n    When b\n```\n")
      ...> |> List.last()
      ~s(Scenario "S" has no Then step)
  '''
  @spec problems(String.t()) :: [String.t()]
  def problems(body) do
    headings = body |> String.replace("\r\n", "\n") |> sections()
    missing(headings) ++ story(headings) ++ reuse(headings)
  end

  @doc ~S'''
  True when a line of a `### Success Criteria` section of `body`, the text of a Card, names a smoke test (`Test:
  smoke`), such as the section `### Success Criteria (Definition of Done)`. The Check `Shipped` waits on the statuses
  of the merge commit only for such a Card, and passes any other Card at once (conductor#514).

      iex> Conductor.Core.CardSpec.smoke?("### Success Criteria\n- The page answers. Test: smoke\n\n### Out of Scope\n- B")
      true
      iex> Conductor.Core.CardSpec.smoke?("### Success Criteria\n- A test passes. Test: unit\n\n### Out of Scope\n- Test: smoke")
      false
  '''
  @spec smoke?(String.t()) :: boolean()
  def smoke?(body) do
    body
    |> String.replace("\r\n", "\n")
    |> sections()
    |> Enum.any?(fn {heading, text} ->
      String.starts_with?(heading, "Success Criteria") and
        Regex.match?(~r/Test:\s*smoke\b/i, text)
    end)
  end

  @doc ~S'''
  The lines of the `### Enforced Rules` section of `body`, the text of a Card: each bullet
  line, trimmed, with no bullet. [] when the Card has no such section, or when it says `None.`

      iex> Conductor.Core.CardSpec.enforced_rules("### Enforced Rules\n- A rule: `test/a_test.exs`.\n\n### Out of Scope\n- B")
      ["A rule: `test/a_test.exs`."]
      iex> Conductor.Core.CardSpec.enforced_rules("### Enforced Rules\nNone.\n")
      []
  '''
  @spec enforced_rules(String.t()) :: [String.t()]
  def enforced_rules(body) do
    headings = body |> String.replace("\r\n", "\n") |> sections()
    text = headings["Enforced Rules"] || ""
    for [_line, item] <- Regex.scan(~r/^\s*[-*]\s+(.+)$/m, text), do: String.trim(item)
  end

  @doc ~S'''
  The first paragraph of the `### Now We Can` section of `body`, the text of a Card, or of `### What It Removes` for a
  cleanup Card, on one line: what the Card gives, for the top Lane card of the Progress page (conductor#427). nil when
  the Card has neither section.

      iex> Conductor.Core.CardSpec.summary("### Now We Can\nThe Owner sees\nthe graph.\n\nMore.\n\n### Why It Matters\nA.")
      "The Owner sees the graph."
      iex> Conductor.Core.CardSpec.summary("### Why It Matters\nA.")
      nil
  '''
  @spec summary(String.t()) :: String.t() | nil
  def summary(body) do
    headings = body |> String.replace("\r\n", "\n") |> sections()

    case headings["Now We Can"] || headings["What It Removes"] do
      nil ->
        nil

      text ->
        text
        |> String.trim()
        |> String.split(~r/\n\s*\n/, parts: 2)
        |> hd()
        |> String.split()
        |> Enum.join(" ")
    end
  end

  @doc ~S'''
  The check files that `line` names: each path in backticks under `test/`, `credo/` or `scripts/`, with a file
  extension, in order. A line that says `checked by review:` names no check file to build, so it gives [].

      iex> Conductor.Core.CardSpec.check_files("Rule 3 (`guide.md#a`): `test/architecture/a_test.exs`.")
      ["test/architecture/a_test.exs"]
      iex> Conductor.Core.CardSpec.check_files("Rule: checked by review: `test/a_test.exs` cannot see it.")
      []
  '''
  @spec check_files(String.t()) :: [String.t()]
  def check_files(line) do
    if by_review?(line),
      do: [],
      else:
        @check_file |> Regex.scan(line, capture: :all_but_first) |> List.flatten() |> Enum.uniq()
  end

  @doc ~S"""
  True when `line` says `checked by review:` or `rated by review:`: a rule that no code can check.

      iex> Conductor.Core.CardSpec.by_review?("A rule: checked by review: no code reads prose.")
      true
  """
  @spec by_review?(String.t()) :: boolean()
  def by_review?(line), do: Regex.match?(@checked_by_review, line)

  @doc ~S"""
  True when `line`, a line of a guide, marks the rule of its section as checked by the code review: it holds
  `(checked by review:`, or `(rated by review:` (`rated_mark?/1`). A marker in backticks only names the marker.

      iex> Conductor.Core.CardSpec.review_mark?("Do it (checked by review: no test reads it).")
      true
      iex> Conductor.Core.CardSpec.review_mark?("A line `(checked by review: ...)` names the marker.")
      false
  """
  @spec review_mark?(String.t()) :: boolean()
  def review_mark?(line), do: Regex.match?(@review_mark, line)

  @doc ~S"""
  True when `line`, a line of a guide, holds `(rated by review:`. Such a line marks the rule of its section as rated by
  the code review (conductor#643). The review records a miss of a rated rule and never blocks a Card for it.

      iex> Conductor.Core.CardSpec.rated_mark?("Write short sentences (rated by review: a reader judges each line).")
      true
      iex> Conductor.Core.CardSpec.rated_mark?("Do it (checked by review: no test reads it).")
      false
  """
  @spec rated_mark?(String.t()) :: boolean()
  def rated_mark?(line), do: Regex.match?(@rated_mark, line)

  @doc ~S"""
  The reason after `checked by review:` or `rated by review:` in `line`, with no last period: nil when `line` has no
  marker.

      iex> Conductor.Core.CardSpec.review_reason("A rule: checked by review: no code reads prose.")
      "no code reads prose"
  """
  @spec review_reason(String.t()) :: String.t() | nil
  def review_reason(line) do
    case Regex.run(@review_reason, line) do
      [_match, reason] -> reason
      nil -> nil
    end
  end

  # Each required section that `headings` lacks.
  defp missing(headings) do
    for {named, accepted} <- @sections, not Enum.any?(accepted, &Map.has_key?(headings, &1)) do
      "no section " <> Enum.map_join(named, " or ", &("### " <> &1))
    end
  end

  # The problems of the Story; none when the Card has no Story section, which `missing/1` names.
  defp story(%{"Story" => text}) do
    case gherkin(text) do
      nil -> ["the Story has no gherkin block"]
      gherkin -> gherkin_problems(gherkin, "the Story")
    end
  end

  defp story(_headings), do: []

  # The problem of the Reuse answers (rule 3); none when the Card has no Audit section, which `missing/1` names.
  defp reuse(%{"Audit" => text}) do
    if Regex.match?(@reuse, unfenced(text)),
      do: [],
      else: ["the Audit has no line that starts with Reuse: (the answers to the reuse rule)"]
  end

  defp reuse(_headings), do: []

  # `text` with no line of a code fence, and no fence line.
  defp unfenced(text) do
    {lines, _fence} =
      text
      |> String.split("\n")
      |> Enum.flat_map_reduce(false, fn line, fence ->
        cond do
          String.starts_with?(String.trim_leading(line), "```") -> {[], not fence}
          fence -> {[], fence}
          true -> {[line], fence}
        end
      end)

    Enum.join(lines, "\n")
  end

  @doc "The text of the first `gherkin` code block of `text`, or nil when it has none."
  @spec gherkin(String.t()) :: String.t() | nil
  def gherkin(text) do
    case Regex.run(~r/^```gherkin[ \t]*\n(.*?)^```/ms, text) do
      [_block, gherkin] -> gherkin
      nil -> nil
    end
  end

  @doc """
  The rules of a well-formed Feature that `gherkin` breaks, each named after `what`, such as `"the Story"`: [] when it
  breaks none. It has a `Feature:` line and a Scenario, Gherkin reads it, and each Scenario has a Given, a When and a
  Then step (rule 2).
  """
  @spec gherkin_problems(String.t(), String.t()) :: [String.t()]
  # The lines come first: Gherkin raises on a Feature with no Scenario, with a message that names no line.
  def gherkin_problems(gherkin, what) do
    cond do
      not Regex.match?(~r/^\s*Feature:/m, gherkin) ->
        [what <> " has no Feature line"]

      not Regex.match?(~r/^\s*(Scenario|Scenario Outline|Example):/m, gherkin) ->
        [what <> " has no Scenario"]

      true ->
        gherkin |> Gherkin.parse() |> feature()
    end
  rescue
    # Gherkin raises on a line it cannot read: that is a broken Feature, not a crash.
    error -> [what <> " does not parse: " <> Exception.message(error)]
  end

  defp feature(%{scenarios: scenarios, background_steps: background}) do
    for scenario <- scenarios,
        keywords = keywords(background ++ scenario_steps(scenario)),
        step <- @steps,
        step not in keywords,
        do: ~s(Scenario "#{scenario.name}" has no #{step} step)
  end

  # The steps of a Scenario. Gherkin reads the first step of a Scenario as its description when that step starts with
  # When, so a step line of the description counts as a step.
  defp scenario_steps(%{steps: steps, description: description}) do
    described =
      for line <- String.split(description, "\n"),
          [_line, keyword] <- [Regex.run(~r/^\s*(Given|When|Then|And|But)\s/, line)],
          do: %{keyword: keyword}

    described ++ steps
  end

  # The keyword of each step, with an `And` or a `But` step as the step before it.
  defp keywords(steps) do
    {keywords, _last} =
      Enum.map_reduce(steps, nil, fn
        %{keyword: keyword}, last when keyword in ["And", "But"] -> {last, last}
        %{keyword: keyword}, _last -> {keyword, keyword}
      end)

    keywords
  end

  # The text of each `### ` section of `body`, by its heading. A line inside a code fence is no heading.
  defp sections(body) do
    {sections, _fence, _heading} =
      body
      |> String.split("\n")
      |> Enum.reduce({%{}, false, nil}, fn line, {sections, fence, heading} ->
        cond do
          String.starts_with?(line, "```") ->
            {append(sections, heading, line), not fence, heading}

          not fence and String.starts_with?(line, "### ") ->
            heading = line |> String.trim_leading("### ") |> String.trim()
            {Map.put_new(sections, heading, ""), fence, heading}

          true ->
            {append(sections, heading, line), fence, heading}
        end
      end)

    sections
  end

  defp append(sections, nil, _line), do: sections
  defp append(sections, heading, line), do: Map.update!(sections, heading, &(&1 <> line <> "\n"))
end
