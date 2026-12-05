defmodule Conductor.Features.AppTemplate11Test do
  # app-template#11: every new app runs its cards' scenarios with Cabbage in mix test from its first day.
  # The example for a new app's first card: it deletes this file and its feature file when it adds its own.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "app-template-11.feature"

  alias Conductor.Features

  @moduletag :tmp_dir

  # The one placeholder form Gitea's fill may meet: a dollar sign followed by {REPO_NAME}, {REPO_NAME_SNAKE}
  # or {REPO_NAME_PASCAL}. \x24 is the dollar sign, written so that this file holds none.
  @placeholder ~r/\x24\{REPO_NAME(_SNAKE|_PASCAL)?\}/

  # Scenario: A card's scenarios run in mix test

  defgiven ~r/^an app made from the template\z/, _, _ do
    :ok
  end

  defwhen ~r/^a card adds a feature file and the steps that run it\z/, _, _ do
    {:ok, %{feature: Path.join(Features.dir(), "app-template-11.feature")}}
  end

  defthen ~r/^mix test runs each scenario of that file\z/, _, %{feature: feature} do
    scenarios = Features.file_scenarios(feature)
    assert MapSet.size(scenarios) == 4
    assert Features.module_scenarios(__MODULE__) == scenarios
    assert __MODULE__ in Features.loaded()
  end

  # Scenario: A feature file that nothing runs fails the tests

  defgiven ~r/^any feature file in an app made from the template\z/, _, _ do
    {:ok, %{fixture: "test/fixtures/features"}}
  end

  defwhen ~r/^no test runs it\z/, _, %{fixture: fixture} do
    {:ok, %{result: Features.check(fixture, Features.loaded())}}
  end

  defthen ~r/^mix test fails and names the file\z/, _, %{result: result} do
    assert result == {:error, "feature files no test runs: unrun.feature"}
  end

  defthen ~r/^a feature file that a test runs, or no feature file at all, passes\z/, _, %{
    tmp_dir: tmp
  } do
    # no feature file at all
    assert Features.check(tmp, Features.loaded()) == :ok
    # one feature file, in a subfolder, that a test runs
    File.mkdir_p!(Path.join(tmp, "sub"))

    File.cp!(
      Path.join(Features.dir(), "app-template-11.feature"),
      Path.join(tmp, "sub/run.feature")
    )

    assert Features.check(tmp, [__MODULE__]) == :ok
    # the same file, once its module is gone, fails
    assert Features.check(tmp, []) == {:error, "feature files no test runs: sub/run.feature"}
  end

  # Scenario: A new app's tests still pass after Gitea fills in its name

  defgiven ~r/^a new app that Gitea makes from the template\z/, _, _ do
    {:ok, %{files: template_files(".gitea/template")}}
  end

  defwhen ~r/^Gitea fills in the app's name\z/, _, %{files: files} do
    # CI fills only the three names (pr-qa.yml, "Fill the template names"); Gitea also changes every other
    # dollar sign, so a file it fills may hold no dollar sign but the placeholders.
    {:ok, %{stray: for(file <- files, line <- stray_dollar_lines(file), do: line)}}
  end

  defthen ~r/^the new app's tests still pass\z/, _, %{files: files, stray: stray} do
    # A new app has no .gitea/template (Gitea deletes it): its names are filled and there is nothing to check.
    if File.exists?(".gitea/template"), do: assert("mix.exs" in files and "AGENTS.md" in files)
    assert stray == [], "Gitea's fill would change a dollar sign in: #{Enum.join(stray, ", ")}"
  end

  # Scenario: Cabbage never reaches production

  defwhen ~r/^its production dependencies are listed\z/, _, _ do
    {out, status} = System.cmd("mix", ["deps.tree", "--only", "prod"], stderr_to_stdout: true)
    assert status == 0, out
    {:ok, %{deps: out}}
  end

  defthen ~r/^Cabbage is not among them\z/, _, %{deps: deps} do
    # the list is real: the app's own production dependency is in it
    assert deps =~ "req"

    # Gherkin, the parser that Cabbage uses, is a production dependency of Conductor since conductor#199: SpecValid
    # reads each Card's Story with it.
    refute deps =~ "cabbage"
  end

  # The files a list in the format of .gitea/template names; none when the app has no list.
  defp template_files(list) do
    patterns =
      if File.exists?(list),
        do:
          list
          |> File.read!()
          |> String.split("\n", trim: true)
          |> Enum.reject(&String.starts_with?(&1, "#")),
        else: []

    for pattern <- patterns,
        file <- Path.wildcard(String.trim(pattern), match_dot: true),
        File.regular?(file),
        uniq: true,
        do: file
  end

  # "file:line" for each line of file with a dollar sign that is not part of a placeholder.
  defp stray_dollar_lines(file) do
    for {line, n} <- file |> File.read!() |> String.split("\n") |> Enum.with_index(1),
        line |> String.replace(@placeholder, "") |> String.contains?("\x24"),
        do: "#{file}:#{n}"
  end
end
