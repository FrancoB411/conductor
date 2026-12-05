defmodule Conductor.Features.Conductor218Test do
  # dendral/conductor#218: one pattern of .credo.exs exempts every module whose only job is to hold a list from Credo's
  # ModuleDependencies check, and the limit of 10 stays for every other module. Each step runs the check with the
  # settings of .credo.exs, and with its `files:` setting as `mix credo` applies it (Conductor.CodeSimple).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-218.feature"

  alias Conductor.CodeSimple

  # The file names that .credo.exs left out one by one before this Card.
  @old_names [
    "lib/conductor/commands.ex",
    "lib/conductor/runtime/command_modules.ex",
    "lib/conductor/core.ex"
  ]

  # Scenario: A new list module passes with no new exception

  defgiven ~r/^a module whose only job is to hold a list of more than 10 modules\z/, _, _ do
    {:ok, %{module: "Conductor.Runtime.CheckModules", count: 12}}
  end

  defgiven ~r/^it matches the one pattern\z/, _, %{module: module, count: count} do
    file = "lib/conductor/runtime/check_modules.ex"
    assert CodeSimple.excluded?(file)
    {:ok, %{source: CodeSimple.list_module(module, count, file)}}
  end

  defwhen ~r/^Credo runs\z/, _, %{source: source} do
    {:ok, %{issues: CodeSimple.module_dependencies_issues(source)}}
  end

  defthen ~r/^the build passes, and .credo.exs has no new file name\z/, _, %{issues: issues} do
    assert issues == []

    names = CodeSimple.excluded_names()
    refute Enum.any?(names, &String.ends_with?(&1, "_modules.ex"))
    assert Enum.filter(names, &(&1 in @old_names)) == []
  end

  # Scenario: A working module over the limit still fails

  defgiven ~r/^a module with more than 10 dependencies that does not match the pattern\z/, _, _ do
    {_source, file} = source = CodeSimple.module_with_deps(11)
    refute CodeSimple.excluded?(file)
    {:ok, %{source: source}}
  end

  defthen ~r/^the build fails and names the module and its number of dependencies\z/, _, %{
    issues: issues
  } do
    assert [issue] = issues
    assert issue.trigger == "Conductor.Wide"
    assert issue.message =~ "Module has too many dependencies: 11 (max is 10)"
  end
end
