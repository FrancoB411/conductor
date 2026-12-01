defmodule Conductor.CodeSimple do
  @moduledoc """
  The fixtures and the repo's own settings for the checks that keep the code simple (conductor#23;
  guides/architecture/changing-code.md, "How Conductor Keeps the Code Simple").

  Each test runs a check with the settings in `.credo.exs` or `mix.exs`, so a change to those settings changes the test.
  """

  import Credo.Test.Case, only: [to_source_file: 2, run_check: 3]
  import ExUnit.Assertions, only: [assert: 1, assert_received: 1]

  alias Credo.CLI.Output.Shell
  alias MixUnused.Meta

  @doc "The settings of `check` in the `enabled:` list of `.credo.exs`."
  def credo_params(check) do
    {%{configs: [config | _]}, _binding} = Code.eval_file(".credo.exs")
    {^check, params} = List.keyfind(config.checks.enabled, check, 0)
    params
  end

  @doc "The issues of `check`, with its settings in `.credo.exs`, on `sources` (a list of `{source, file}`)."
  def check_issues(check, sources) do
    sources
    |> Enum.map(fn {source, file} -> to_source_file(source, file) end)
    |> run_check(check, credo_params(check))
  end

  @doc "Asserts that `issues` hold one issue on the copy of `copied_sources/0`, and that it names the original."
  def assert_names_both_places(issues) do
    assert [issue] = Enum.filter(issues, &(&1.filename == "lib/conductor/copy.ex"))
    assert issue.message =~ "lib/conductor/original.ex:2"
    assert issue.line_no == 2
  end

  @doc "The issues that `mix credo` with `argv` and the settings of `.credo.exs` finds in the repo."
  def credo_issues(argv) do
    # Credo prints its report from its own output process, so the test log gets it unless Credo suppresses it.
    Shell.suppress_output(fn ->
      send(self(), {:credo, Credo.run(argv ++ ["--mute-exit-status"])})
    end)

    assert_received {:credo, exec}
    Credo.Execution.get_issues(exec)
  end

  @doc """
  A module in lib/conductor/ and a second module that copies its function: a 3-line pipe of mass 22 (conductor#25).
  The default mass of `DuplicatedCode`, 40, does not catch it.
  """
  def copied_sources do
    [
      {copy_of_body("Conductor.Original"), "lib/conductor/original.ex"},
      {copy_of_body("Conductor.Copy"), "lib/conductor/copy.ex"}
    ]
  end

  defp copy_of_body(module) do
    """
    defmodule #{module} do
      def ready(cards) do
        cards
        |> Enum.filter(&(&1.column == "Build"))
        |> Enum.map(& &1.id)
      end

      # A function of its own, so that only the function above is a copy, not the whole body of the module.
      def name, do: #{inspect(module)}
    end
    """
  end

  @doc "A module in lib/conductor/ that depends on `count` other modules."
  def module_with_deps(count) do
    calls = Enum.map_join(1..count, ", ", &"Conductor.Part#{&1}.run()")

    {"""
     defmodule Conductor.Wide do
       def run, do: [#{calls}]
     end
     """, "lib/conductor/wide.ex"}
  end

  @doc "The mix_unused settings of `mix.exs`, as `mix compile --warnings-as-errors` gives them to the compiler."
  def unused_config do
    MixUnused.Config.build(["--warnings-as-errors"], Mix.Project.config()[:unused])
  end

  @doc "The public function `fun/0` of `module` in `file` at `line`, as mix_unused reads it from the compiled app."
  def export(module, fun, file, line) do
    {{module, fun, 0}, %Meta{signature: "#{fun}()", file: file, line: line}}
  end

  @doc "The diagnostics that the mix_unused compiler shows for `exports`, when nothing calls them."
  def unused_hints(exports) do
    config = unused_config()

    exports
    |> Map.new()
    |> MixUnused.Filter.reject_matching(config.ignore)
    |> then(&MixUnused.Analyze.analyze(config.checks, %{}, &1, config))
  end

  @doc "True when mix_unused fails the build on its messages (the same rule as `Mix.Tasks.Compile.Unused`)."
  def unused_fails?(config) do
    config.severity == :error or (config.severity == :warning and config.warnings_as_errors)
  end
end
