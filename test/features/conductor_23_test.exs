defmodule Conductor.Features.Conductor23Test do
  # dendral/conductor#23: the build fails on copied code and on a module with too many jobs, and shows the code nothing
  # calls. Each step runs the check with the settings of .credo.exs or mix.exs (Conductor.CodeSimple).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-23.feature"

  import Credo.Test.Case, only: [to_source_file: 2, run_check: 3]

  alias Conductor.CodeSimple
  alias Credo.Check.Design.DuplicatedCode
  alias Credo.Check.Refactor.ModuleDependencies

  # Scenario: Copied code fails the build

  defgiven ~r/^a pull request that adds a block of code that is the same as a block in another module\z/,
           _,
           _ do
    {:ok, %{check: DuplicatedCode, sources: CodeSimple.copied_sources()}}
  end

  # The credo step of mix precommit: an issue of a check in the enabled list fails `mix credo --strict`.
  defwhen ~r/^the Engineer runs mix precommit\z/, _, %{check: check, sources: sources} do
    issues =
      sources
      |> Enum.map(fn {source, file} -> to_source_file(source, file) end)
      |> run_check(check, CodeSimple.credo_params(check))

    {:ok, %{issues: issues}}
  end

  defthen ~r/^the build fails and names both places\z/, _, %{issues: issues} do
    assert [issue] = Enum.filter(issues, &(&1.filename == "lib/conductor/copy.ex"))
    assert issue.message =~ "lib/conductor/original.ex:2"
    assert issue.line_no == 2
  end

  # Scenario: A module with too many jobs fails the build

  defgiven ~r/^a pull request that makes a module in lib\/conductor\/ depend on more than 10 other modules\z/,
           _,
           _ do
    {:ok, %{check: ModuleDependencies, sources: [CodeSimple.module_with_deps(11)]}}
  end

  defthen ~r/^the build fails and names the module and its number of dependencies\z/, _, %{
    issues: issues
  } do
    assert [issue] = issues
    assert issue.trigger == "Conductor.Wide"
    assert issue.message =~ "Module has too many dependencies: 11"
  end

  # Scenario: Code that nothing calls is listed

  defgiven ~r/^a public function in lib\/ that no module in lib\/ calls\z/, _, _ do
    {:ok,
     %{exports: [CodeSimple.export(Conductor.Lonely, :lonely, "lib/conductor/lonely.ex", 3)]}}
  end

  # The mix_unused compiler of mix compile, with the settings of mix.exs and the --warnings-as-errors of mix precommit.
  defwhen ~r/^the Engineer runs mix compile\z/, _, %{exports: exports} do
    {:ok, %{hints: CodeSimple.unused_hints(exports)}}
  end

  defthen ~r/^the build shows a warning that names the function and its file and line\z/, _, %{
    hints: hints
  } do
    assert [hint] = hints
    assert hint.message == "Conductor.Lonely.lonely/0 is unused"
    assert {hint.file, hint.position} == {"lib/conductor/lonely.ex", 3}
    refute CodeSimple.unused_fails?(CodeSimple.unused_config())
  end
end
