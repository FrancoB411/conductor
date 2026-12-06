defmodule Conductor.Core.Epic do
  @moduledoc """
  An Epic and its Epic test (guides/architecture/card-lifecycle.md, "Epic done"; conductor#201), as pure functions.

  An Epic is a Card whose `### Epic` section holds a `gherkin` block: its Feature. The Scenarios of the Feature are the
  Epic's definition of done. A Card of the Epic names it on one line of its text: `Epic: <repo>#<number>`, such as
  `Epic: conductor#300`. The Feature must be well formed by the rule of a Card's Story (`Conductor.Core.CardSpec`,
  rule 2): each Card of an Epic whose Feature breaks it fails `SpecValid`.

  The Epic test is two files in the repo of the Card, both named after the Epic: the feature file
  `test/features/epic-<repo>-<number>.feature`, which holds the Scenarios, and its Cabbage runner
  `test/features/epic_<repo>_<number>_test.exs`. A Scenario that does not pass yet carries the `:gap` tag in the
  runner (`@tag :gap`), and `mix test` leaves it out. So CI passes while the Epic is open, and the Epic test passes in
  full when no `:gap` tag is left.

  The Epic test holds the Feature when it holds the same Scenarios: each Scenario's line and its steps, in order, with
  the spaces at each end of a line, empty lines, comments and Gherkin tags left out. The Feature's own lines, such as
  `As the Owner`, do not count.
  """

  alias Conductor.Core.CardSpec

  @line ~r/^\s*Epic:\s*([\w.-]+)#(\d+)\s*$/m
  @scenario ~r/^(Background|Scenario|Scenario Outline|Example):/
  @gap ~r/@(module)?tag[\s(]+:gap\b/
  @marker "<!-- epic-closed "

  @typedoc "One Scenario of a Feature: its line, and the line of each of its steps."
  @type scenario :: %{name: String.t(), steps: [String.t()]}

  @typedoc "The Epic test on one commit: its Scenarios (nil when the commit lacks its feature file), and its :gap tag."
  @type test :: %{commit: String.t(), scenarios: [scenario()] | nil, gap?: boolean()}

  @doc ~S'''
  The Epic that `body`, the text of a Card, names on its `Epic:` line, as `<repo>#<number>`; nil for none.

      iex> Conductor.Core.Epic.of("### Now We Can\nAll.\n\nEpic: conductor#300\n")
      "conductor#300"
      iex> Conductor.Core.Epic.of("### Now We Can\nAll.")
      nil
  '''
  @spec of(String.t()) :: String.t() | nil
  def of(body) do
    case Regex.run(@line, body) do
      [_line, repo, number] -> repo <> "#" <> number
      nil -> nil
    end
  end

  @doc """
  The text of the Feature of `body`, the text of an Epic: the `gherkin` block of its `### Epic` section.
  `{:error, problem}` when it has none.
  """
  @spec feature_text(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def feature_text(body) do
    with {:section, text} when is_binary(text) <- {:section, CardSpec.section(body, "Epic")},
         gherkin when is_binary(gherkin) <- CardSpec.gherkin(text) do
      {:ok, gherkin}
    else
      {:section, nil} -> {:error, "has no section ### Epic"}
      nil -> {:error, "has no gherkin block under ### Epic"}
    end
  end

  @doc """
  The Scenarios of the Feature of `body`, the text of the Epic `epic`, and the rules of a well-formed Feature that it
  breaks, each line naming the Epic: `{scenarios, []}` for a well-formed Feature, `{nil, problems}` otherwise.
  """
  @spec feature(String.t(), String.t()) :: {[scenario()] | nil, [String.t()]}
  def feature(epic, body) do
    what = "the Feature of the Epic " <> epic

    with {:ok, gherkin} <- feature_text(body),
         [] <- CardSpec.gherkin_problems(gherkin, what) do
      {scenarios(gherkin), []}
    else
      {:error, problem} -> {nil, ["the Epic " <> epic <> " " <> problem]}
      problems -> {nil, Enum.map(problems, &named(&1, what))}
    end
  end

  # A problem of a Scenario's steps names its Scenario but not the Epic: it gets the Epic's name in front.
  defp named(problem, what),
    do: if(String.starts_with?(problem, what), do: problem, else: what <> ": " <> problem)

  # The Scenarios of `gherkin`, the text of a Feature, in order: each Scenario's line with the lines of its steps. A
  # Background counts as a Scenario. The lines before the first Scenario do not count.
  defp scenarios(gherkin) do
    gherkin
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == "" or String.starts_with?(&1, ["#", "@"])))
    |> Enum.reduce([], fn line, scenarios ->
      cond do
        Regex.match?(@scenario, line) -> [%{name: line, steps: []} | scenarios]
        scenarios == [] -> scenarios
        true -> List.update_at(scenarios, 0, &%{&1 | steps: &1.steps ++ [line]})
      end
    end)
    |> Enum.reverse()
  end

  @doc """
  The Epic test of `epic` on `commit`, from the text of its feature file and of its runner on that commit: `""` for a
  file that the commit lacks.
  """
  @spec test(String.t(), String.t(), String.t()) :: test()
  def test(commit, feature, runner),
    do: %{
      commit: commit,
      scenarios: if(feature == "", do: nil, else: scenarios(feature)),
      gap?: Regex.match?(@gap, runner)
    }

  @doc "The path of the feature file of the Epic test of `epic`."
  @spec feature_path(String.t()) :: String.t()
  def feature_path(epic),
    do: "test/features/epic-" <> String.replace(epic, "#", "-") <> ".feature"

  @doc "The path of the Cabbage runner of the Epic test of `epic`."
  @spec runner_path(String.t()) :: String.t()
  def runner_path(epic),
    do: "test/features/epic_" <> String.replace(epic, ~r/[#.-]/, "_") <> "_test.exs"

  @doc """
  True when the Epic test `test` on `head` holds `scenarios`, the Scenarios of the Epic's newest Feature. False when
  the Feature is not well formed (`scenarios` is nil), and when the test is of another commit.
  """
  @spec matches?([scenario()] | nil, test() | nil, String.t() | nil) :: boolean()
  def matches?(scenarios, %{commit: head, scenarios: scenarios}, head) when is_list(scenarios),
    do: true

  def matches?(_scenarios, _test, _head), do: false

  @doc """
  True when a merge of `head` meets the open Epic of `scenarios`: the Epic test on `head` holds the Scenarios of its
  newest Feature and carries no `:gap` tag, so every Scenario passes.
  """
  @spec met?([scenario()] | nil, test() | nil, String.t() | nil) :: boolean()
  def met?(scenarios, test, head), do: matches?(scenarios, test, head) and not test.gap?

  @doc """
  The comment with which Conductor closes `epic` after the merge of `head`, the newest commit of the pull request of
  `card`. It ends with the marker that `closed?/1` finds, and the marker `from=conductor`, so no reader takes it for
  a Comment of a person (`Conductor.Core.Facts.Comments`).
  """
  @spec closed_text(String.t(), String.t(), String.t()) :: String.t()
  def closed_text(epic, card, head),
    do:
      "Card #{card} merged at commit #{head}, and every Scenario of the Epic test of #{epic} passes on it: " <>
        "the Epic test carries no `:gap` tag. Conductor closes this Epic.\n\n" <>
        @marker <> "card=#{card} commit=#{head} -->\n<!-- from=conductor -->"

  @doc "True when one of `comments`, the texts of Conductor's comments on an Epic, is the comment that closes it."
  @spec closed?([String.t()]) :: boolean()
  def closed?(comments), do: Enum.any?(comments, &String.contains?(&1, @marker))
end
