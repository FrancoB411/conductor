defmodule Conductor.Features do
  @moduledoc """
  Finds the feature files that no Cabbage test and no pending stub runs (AGENTS.md, "Testing").

  A module compiled from `use Cabbage.Feature, file: ...` keeps no `file:`, so a feature file counts as run when
  one loaded module has a scenario test for each of its scenarios, by name and line, and no other: a Cabbage module,
  or a stub of `Conductor.PendingFeature` (conductor#138). That also proves each scenario of the file became a test.
  """

  @doc "The folder Cabbage reads feature files from (its `:features` setting, default `test/features/`)."
  def dir, do: Cabbage.base_path()

  @doc "`:ok`, or `{:error, message}` that names each feature file under `dir` no module in `modules` runs."
  def check(dir \\ dir(), modules \\ loaded()) do
    case unrun(dir, modules) do
      [] -> :ok
      files -> {:error, "feature files no test runs: #{Enum.join(files, ", ")}"}
    end
  end

  @doc "The feature files under `dir`, relative to it, that no module in `modules` runs."
  def unrun(dir, modules) do
    run = MapSet.new(modules, &module_scenarios/1)

    for path <- Path.wildcard(Path.join(dir, "**/*.feature")),
        not MapSet.member?(run, file_scenarios(path)),
        do: Path.relative_to(path, dir)
  end

  @doc "Every loaded test module that runs at least one scenario: a Cabbage module or a pending stub."
  def loaded do
    for {module, _} <- :code.all_loaded(),
        function_exported?(module, :__ex_unit__, 0),
        MapSet.size(module_scenarios(module)) > 0,
        do: module
  end

  @doc "The scenarios of a feature file as `{name, line}`, read with Cabbage's own loader."
  def file_scenarios(path) do
    feature = path |> File.read!() |> Cabbage.Feature.Loader.load_from_string()
    MapSet.new(feature.scenarios, &{&1.name, &1.line})
  end

  @doc "The scenarios a module runs as `{name, line}`, one for each of its scenario tests."
  def module_scenarios(module) do
    for %{tags: %{test_type: :scenario} = tags} <- module.__ex_unit__().tests,
        into: MapSet.new(),
        do: {tags.describe, tags.line}
  end
end
