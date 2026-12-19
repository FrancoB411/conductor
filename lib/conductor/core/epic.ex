defmodule Conductor.Core.Epic do
  @moduledoc """
  An Epic and its Epic test (guides/architecture/card-lifecycle.md, "Epic done"; conductor#201), as pure functions.

  An Epic is a milestone of the GitHost whose description holds a `gherkin` block: its Feature (conductor#425). Each
  Card in that milestone is a Card of the Epic; no Card names its Epic in its text. Conductor names the Epic
  `<repo>#m<id>`, such as `conductor#m7`, from the repo and the id of the milestone. A milestone with no `gherkin` block
  is a plain milestone, and no Epic. The Scenarios of the Feature are the Epic's definition of done. The Feature must
  be well formed by the rule of a Card's Story (`Conductor.Core.CardSpec`, rule 2): each Card of an Epic whose Feature
  breaks it fails `SpecValid`.

  The Epic test is two files in the repo of the Card, both named after the milestone: the feature file
  `test/features/epic-<repo>-m<id>.feature`, which holds the Scenarios, and its Cabbage runner
  `test/features/epic_<repo>_m<id>_test.exs`. A Scenario that does not pass yet carries the `:gap` tag in the
  runner (`@tag :gap`), and `mix test` leaves it out. So CI passes while the Epic is open, and the Epic test passes in
  full when no `:gap` tag is left.

  The Epic test holds the Feature when it holds the same Scenarios: each Scenario's line and its steps, in order, with
  the spaces at each end of a line, empty lines, comments and Gherkin tags left out. The Feature's own lines, such as
  `As the Owner`, do not count.
  """

  alias Conductor.Core.CardSpec

  @scenario ~r/^(Background|Scenario|Scenario Outline|Example):/
  @gap ~r/@(module)?tag[\s(]+:gap\b/
  @marker "<!-- epic-closed "

  @typedoc "One Scenario of a Feature: its line, and the line of each of its steps."
  @type scenario :: %{name: String.t(), steps: [String.t()]}

  @typedoc "The Epic test on one commit: its Scenarios (nil when the commit lacks its feature file), and its :gap tag."
  @type test :: %{commit: String.t(), scenarios: [scenario()] | nil, gap?: boolean()}

  @doc ~S'''
  The Epic of the milestone with the id `milestone` of the repo of `card`, as `<repo>#m<id>`; nil for a Card in no
  milestone. The milestone is an Epic only when its description holds a Feature (`feature_text/1`).

      iex> Conductor.Core.Epic.name("conductor#417", 7)
      "conductor#m7"
      iex> Conductor.Core.Epic.name("conductor#417", nil)
      nil
  '''
  @spec name(String.t(), pos_integer() | nil) :: String.t() | nil
  def name(_card, nil), do: nil

  def name(card, milestone) do
    [repo, _number] = String.split(card, "#", parts: 2)
    repo <> "#m" <> Integer.to_string(milestone)
  end

  @doc ~S'''
  The Epic `epic` with the text of its Feature `feature`, as the first prompt of an Engineer holds it; nil when either
  is nil, as for a Card of no Epic. A Command gets both from the Facts (conductor#526).

      iex> Conductor.Core.Epic.with_feature("conductor#m7", "Feature: F\n")
      %{epic: "conductor#m7", feature: "Feature: F\n"}
      iex> Conductor.Core.Epic.with_feature(nil, nil)
      nil
  '''
  @spec with_feature(String.t() | nil, String.t() | nil) ::
          %{epic: String.t(), feature: String.t()} | nil
  def with_feature(epic, feature) when is_binary(epic) and is_binary(feature),
    do: %{epic: epic, feature: feature}

  def with_feature(_epic, _feature), do: nil

  @doc ~S'''
  The repo and the id of the milestone of `epic`.

      iex> Conductor.Core.Epic.milestone("app-template#m12")
      {"app-template", 12}
  '''
  @spec milestone(String.t()) :: {String.t(), pos_integer()}
  def milestone(epic) do
    [repo, "m" <> id] = String.split(epic, "#", parts: 2)
    {repo, String.to_integer(id)}
  end

  @doc ~S'''
  The text of the Feature of `description`, the description of a milestone: its first `gherkin` block. Nil for a plain
  milestone, which has none.

      iex> Conductor.Core.Epic.feature_text("Dates.\n```gherkin\nFeature: F\n```\n")
      "Feature: F\n"
      iex> Conductor.Core.Epic.feature_text("The Cards of the Known breaks list.")
      nil
  '''
  @spec feature_text(String.t()) :: String.t() | nil
  def feature_text(description), do: CardSpec.gherkin(description)

  @doc """
  The Scenarios of `gherkin`, the text of the Feature of the Epic `epic`, and the rules of a well-formed Feature that
  it breaks, each line naming the Epic: `{scenarios, []}` for a well-formed Feature, `{nil, problems}` otherwise.
  """
  @spec feature(String.t(), String.t()) :: {[scenario()] | nil, [String.t()]}
  def feature(epic, gherkin) do
    what = "the Feature of the Epic " <> epic

    case CardSpec.gherkin_problems(gherkin, what) do
      [] -> {scenarios(gherkin), []}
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
  The comment that Conductor writes on the merged Card when it closes `epic`, the milestone `milestone` (its title and
  the address of its page), after the merge of `head`, the newest commit of the Card's pull request. It ends with the
  marker that `closed?/1` finds, and the marker `from=conductor`, so no reader takes it for a Comment of a person
  (`Conductor.Core.Facts.Comments`).
  """
  @spec closed_text(String.t(), %{title: String.t(), url: String.t()}, String.t()) :: String.t()
  def closed_text(epic, milestone, head),
    do:
      "This Card merged at commit #{head}, and every Scenario of the Epic test of the milestone " <>
        "[#{milestone.title}](#{milestone.url}) passes on it: the Epic test carries no `:gap` tag. " <>
        "Conductor closes the milestone.\n\n" <>
        @marker <> "epic=#{epic} commit=#{head} -->\n<!-- from=conductor -->"

  @doc "True when one of `comments`, the texts of Conductor's comments on a Card, is the comment that closes its Epic."
  @spec closed?([String.t()]) :: boolean()
  def closed?(comments), do: Enum.any?(comments, &String.contains?(&1, @marker))
end
