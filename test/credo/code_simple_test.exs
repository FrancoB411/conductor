defmodule Conductor.CodeSimpleTest do
  @moduledoc """
  The checks that keep the code simple (conductor#23): copied code and a module with too many jobs fail the build,
  and mix_unused shows the code nothing calls. Each test uses the settings of `.credo.exs` and `mix.exs`.
  """

  use Credo.Test.Case

  alias Conductor.CodeSimple
  alias Credo.Check.Design.DuplicatedCode
  alias Credo.Check.Refactor.ModuleDependencies

  test "a copied 3-line function gives one issue on the copy that names both files" do
    DuplicatedCode
    |> CodeSimple.check_issues(CodeSimple.copied_sources())
    |> CodeSimple.assert_names_both_places()
  end

  test "a module in lib/conductor/ with 11 dependencies gives one issue" do
    {source, file} = CodeSimple.module_with_deps(11)

    source
    |> to_source_file(file)
    |> run_check(ModuleDependencies, CodeSimple.credo_params(ModuleDependencies))
    |> assert_issue(fn issue ->
      assert issue.trigger == "Conductor.Wide"
      assert issue.message =~ "too many dependencies: 11 (max is 10)"
    end)
  end

  test "a module in lib/conductor/ with 10 dependencies gives no issue" do
    {source, file} = CodeSimple.module_with_deps(10)

    source
    |> to_source_file(file)
    |> run_check(ModuleDependencies, CodeSimple.credo_params(ModuleDependencies))
    |> refute_issues()
  end

  # dendral/conductor#56: the dev compile of mix precommit and CI fails on code that nothing calls.
  test "mix_unused runs in dev only, and fails the build with --warnings-as-errors" do
    config = CodeSimple.unused_config()

    assert :unused in Conductor.MixProject.compilers(:dev)
    refute :unused in Mix.Project.config()[:compilers]
    assert config.severity == :warning
    assert CodeSimple.unused_fails?(config)
  end

  # Contract: the real compiled app, read as the mix_unused compiler reads it.
  test "mix_unused leaves out every function that Phoenix, Ecto or Swoosh generates or calls by name" do
    config = CodeSimple.unused_config()

    generated =
      :conductor
      |> MixUnused.Exports.application()
      |> MixUnused.Filter.reject_matching(config.ignore)
      |> Map.keys()
      |> Enum.filter(&generated?/1)

    assert generated == []
  end

  @wiring [
    Conductor.Runtime.Storage.Repo,
    Conductor.Mailer,
    ConductorWeb.Gettext,
    ConductorWeb.Router,
    ConductorWeb.Endpoint,
    ConductorWeb.CoreComponents,
    ConductorWeb.Layouts
  ]

  defp generated?({module, fun, _arity}) do
    name = Atom.to_string(fun)

    module in @wiring or fun == :child_spec or String.starts_with?(name, "__") or
      String.ends_with?(inspect(module), ["Controller", "HTML", "JSON"])
  end

  defp guide_section(heading, level) do
    "guides/architecture/changing-code.md"
    |> File.read!()
    |> String.split("#{level} #{heading}\n")
    |> Enum.at(1, "")
    |> String.split(~r/^#{level} /m)
    |> hd()
  end

  test "the copied code paragraph says the limit of .credo.exs: a copied 3-line function" do
    paragraph = guide_section("Copied Code", "###")
    mass = CodeSimple.credo_params(DuplicatedCode)[:mass_threshold]

    assert mass == 20
    assert paragraph =~ "mass of #{mass} or more"
    assert paragraph =~ "3-line function"
  end

  # dendral/conductor#218: one pattern leaves out each module whose only job is to hold a list of modules.
  test "the limit stays 10, and the one pattern leaves out each list module and no working module" do
    assert CodeSimple.credo_params(ModuleDependencies)[:max_deps] == 10

    for file <- [
          "lib/conductor/commands_modules.ex",
          "lib/conductor/core_modules.ex",
          "lib/conductor/runtime/command_modules.ex"
        ] do
      assert File.exists?(file)
      assert CodeSimple.excluded?(file)
      refute file in CodeSimple.excluded_names()
    end

    refute CodeSimple.excluded?("lib/conductor/runtime/deploy/decision.ex")
    refute CodeSimple.excluded?("lib/conductor/scope.ex")
  end

  # The Owner's review proves the paragraph's words; this test checks only its structure (dendral/guides testing.md).
  # conductor#219: a guide links no single record; the decision log names the current record of the check.
  test "the paragraph of the module dependencies check links no record, and names no list module file" do
    paragraph = guide_section("A Module With Too Many Jobs", "###")

    refute paragraph =~ "docs/decisions/"

    assert File.read!("docs/decisions/README.md") =~
             "20261205042011-list-modules-by-one-pattern.md"

    for file <- [
          "commands_modules.ex",
          "core_modules.ex",
          "command_modules.ex",
          "lib/conductor/commands.ex",
          "lib/conductor/core.ex"
        ],
        do: refute(paragraph =~ file)
  end

  # The section "A Module Named for Its List" holds the one rule that no check keeps, with its review mark
  # (conductor#529).
  test "the guide section names the three checks" do
    section = guide_section("How Conductor Keeps the Code Simple", "##")

    titles = Regex.scan(~r/^### (.+)$/m, section, capture: :all_but_first) |> List.flatten()

    assert titles == [
             "Copied Code",
             "A Module With Too Many Jobs",
             "A Module Named for Its List",
             "Code That Nothing Calls"
           ]
  end
end
