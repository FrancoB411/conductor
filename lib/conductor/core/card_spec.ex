defmodule Conductor.Core.CardSpec do
  @moduledoc """
  The syntactic rules of a Card's spec (guides/architecture/validation-and-review.md, section 2; conductor#199). The
  `SpecValid` Check passes a Card whose text breaks no rule, and the `spec-invalid` Stop names each rule it breaks.

  The rules:

  1. **The required sections.** The text has each section heading that the card-writing guide of dendral/guides
     requires and that the Cards of Conductor hold: `### Now We Can` (or `### What It Removes`, for a cleanup Card),
     `### Why It Matters`, `### Story`, `### Success Criteria`, `### Implementation Plan` and `### Out of Scope`. A
     heading inside a code fence is no section.
  2. **A well-formed Story.** The Story section holds a `gherkin` code block. Gherkin, the parser that Cabbage reads
     the feature tests with, reads it, so a Story that passes is a feature file that Cabbage reads. It has a `Feature:`
     line and a Scenario, and each Scenario has a Given, a When and a Then step. The Background's steps count in each
     Scenario, and an `And` or a `But` step counts as the step before it.

  A pure function: the same text always gives the same problems.
  """

  # Each required section: one heading, or a list of headings of which one is enough.
  @sections [
    ["Now We Can", "What It Removes"],
    "Why It Matters",
    "Story",
    "Success Criteria",
    "Implementation Plan",
    "Out of Scope"
  ]

  @steps ["Given", "When", "Then"]

  @doc ~S'''
  The rules that `body`, the text of a Card, breaks, one line each, in the order of the rules: [] when it breaks none.

      iex> Conductor.Core.CardSpec.problems("### Now We Can\nAll.")
      ["no section ### Why It Matters", "no section ### Story", "no section ### Success Criteria",
       "no section ### Implementation Plan", "no section ### Out of Scope"]
      iex> Conductor.Core.CardSpec.problems("### Story\n```gherkin\nFeature: F\n  Scenario: S\n    Given a\n    When b\n```\n")
      ...> |> List.last()
      ~s(Scenario "S" has no Then step)
  '''
  @spec problems(String.t()) :: [String.t()]
  def problems(body) do
    headings = body |> String.replace("\r\n", "\n") |> sections()
    missing(headings) ++ story(headings)
  end

  # Each required section that `headings` lacks.
  defp missing(headings) do
    for section <- @sections, not Enum.any?(List.wrap(section), &Map.has_key?(headings, &1)) do
      "no section " <> Enum.map_join(List.wrap(section), " or ", &("### " <> &1))
    end
  end

  # The problems of the Story; none when the Card has no Story section, which `missing/1` names.
  defp story(%{"Story" => text}) do
    case Regex.run(~r/^```gherkin[ \t]*\n(.*?)^```/ms, text) do
      [_block, gherkin] -> parse(gherkin)
      nil -> ["the Story has no gherkin block"]
    end
  end

  defp story(_headings), do: []

  # The lines come first: Gherkin raises on a Story with no Scenario, with a message that names no line.
  defp parse(gherkin) do
    cond do
      not Regex.match?(~r/^\s*Feature:/m, gherkin) ->
        ["the Story has no Feature line"]

      not Regex.match?(~r/^\s*(Scenario|Scenario Outline|Example):/m, gherkin) ->
        ["the Story has no Scenario"]

      true ->
        gherkin |> Gherkin.parse() |> feature()
    end
  rescue
    # Gherkin raises on a line it cannot read: that is a broken Story, not a crash.
    error -> ["the Story does not parse: " <> Exception.message(error)]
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
