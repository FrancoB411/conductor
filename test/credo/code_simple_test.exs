defmodule Conductor.CodeSimpleTest do
  @moduledoc """
  The checks that keep the code simple (conductor#23): copied code and a module with too many jobs fail the build,
  and mix_unused shows the code nothing calls. Each test uses the settings of `.credo.exs` and `mix.exs`.
  """

  use Credo.Test.Case

  alias Conductor.CodeSimple
  alias Credo.Check.Design.DuplicatedCode
  alias Credo.Check.Refactor.ModuleDependencies

  test "copied code gives one issue on the copy that names both files" do
    CodeSimple.copied_sources()
    |> Enum.map(fn {source, file} -> to_source_file(source, file) end)
    |> run_check(DuplicatedCode, CodeSimple.credo_params(DuplicatedCode))
    |> assert_issues(fn issues ->
      assert [issue] = Enum.filter(issues, &(&1.filename == "lib/conductor/copy.ex"))
      assert issue.message =~ "lib/conductor/original.ex"
    end)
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

  test "mix_unused shows a hint and never fails the build, also with --warnings-as-errors" do
    config = CodeSimple.unused_config()

    assert :unused in Mix.Project.config()[:compilers]
    assert config.severity == :hint
    refute CodeSimple.unused_fails?(config)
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

  test "the guide section names the three checks" do
    section =
      "guides/architecture/changing-code.md"
      |> File.read!()
      |> String.split("## How Conductor Keeps the Code Simple\n")
      |> Enum.at(1, "")
      |> String.split(~r/^## /m)
      |> hd()

    titles = Regex.scan(~r/^### (.+)$/m, section, capture: :all_but_first) |> List.flatten()

    assert titles == ["Copied Code", "A Module With Too Many Jobs", "Code That Nothing Calls"]
  end
end
