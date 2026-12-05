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

  @doc "A module `module` in `file` whose only job is to hold a list of `count` other modules."
  def list_module(module, count, file) do
    names = Enum.map_join(1..count, ",\n    ", &"Conductor.Part#{&1}")

    {"""
     defmodule #{module} do
       @modules [
         #{names}
       ]

       def all, do: @modules
     end
     """, file}
  end

  @doc """
  The issues of Credo's `ModuleDependencies` check on `{source, file}`, with its settings in `.credo.exs`. The check
  skips a file that its `files: %{excluded: ...}` setting matches, as `mix credo` does (`Credo.Check.Runner`).
  """
  def module_dependencies_issues({_source, file} = source) do
    if excluded?(file),
      do: [],
      else: check_issues(Credo.Check.Refactor.ModuleDependencies, [source])
  end

  @doc "True when the `files: %{excluded: ...}` setting of `ModuleDependencies` in `.credo.exs` leaves out `file`."
  def excluded?(file),
    do: Credo.Sources.filename_matches?(file, module_dependencies_excluded())

  @doc "The file names, not the patterns, that `ModuleDependencies` leaves out in `.credo.exs`."
  def excluded_names, do: Enum.filter(module_dependencies_excluded(), &is_binary/1)

  defp module_dependencies_excluded,
    do: credo_params(Credo.Check.Refactor.ModuleDependencies)[:files][:excluded]

  @doc "The mix_unused settings of `mix.exs`, as `mix compile --warnings-as-errors` gives them to the compiler."
  def unused_config do
    MixUnused.Config.build(["--warnings-as-errors"], Mix.Project.config()[:unused])
  end

  @doc "The public function `fun/0` of `module` in `file` at `line`, as mix_unused reads it from the compiled app."
  def export(module, fun, file, line) do
    {{module, fun, 0}, %Meta{signature: "#{fun}()", file: file, line: line}}
  end

  @doc "The diagnostics that the mix_unused compiler shows for `exports`, when nothing calls them."
  def unused_hints(exports), do: unused_hints(exports, %{})

  defp unused_hints(exports, calls) do
    config = unused_config()

    exports
    |> Map.new()
    |> MixUnused.Filter.reject_matching(config.ignore)
    |> then(&MixUnused.Analyze.analyze(config.checks, calls, &1, config))
  end

  @doc "The step of `mix precommit` and of CI that compiles `lib/` alone with the mix_unused compiler (conductor#56)."
  def unused_compile, do: "env MIX_ENV=dev mix compile --warnings-as-errors"

  @doc "The shell commands of the `precommit` alias of mix.exs, each `cmd` step with no `cmd`."
  def precommit_steps do
    for "cmd " <> command <- Mix.Project.config()[:aliases][:precommit], do: command
  end

  @doc "The commands of the `run:` steps of the CI workflow."
  def ci_steps do
    for [_line, command] <-
          Regex.scan(~r/^\s*run: (.+)$/m, File.read!(".gitea/workflows/pr-qa.yml")),
        do: String.trim(command)
  end

  @doc """
  What the dev compile of `unused_compile/0` gives for `exports` with `calls`, each `{caller, file, mfa}`: `:ok`, or
  `{:error, hints}`. The dev compile compiles only the folders of `elixirc_paths(:dev)` of mix.exs, so it sees no call
  from a file outside them, and it runs mix_unused only when `compilers(:dev)` lists it.
  """
  def unused_result(exports, calls) do
    hints =
      if :unused in Conductor.MixProject.compilers(:dev),
        do: unused_hints(exports, dev_calls(calls)),
        else: []

    if hints != [] and unused_fails?(unused_config()), do: {:error, hints}, else: :ok
  end

  # The calls that the dev compile sees, by caller module, as the mix_unused tracer records them.
  defp dev_calls(calls) do
    paths = Conductor.MixProject.elixirc_paths(:dev)

    calls
    |> Enum.filter(fn {_caller, file, _mfa} ->
      Enum.any?(paths, &String.starts_with?(file, &1 <> "/"))
    end)
    |> Enum.group_by(&elem(&1, 0), fn {_caller, _file, mfa} -> {mfa, %{caller: {:run, 0}}} end)
  end

  @doc "Runs the dev compile of `unused_compile/0` in `dir`, and gives its output and exit status."
  def run_unused_compile(dir) do
    ["env", "MIX_ENV=dev", "mix" | args] = String.split(unused_compile())
    System.cmd("mix", args, cd: dir, env: [{"MIX_ENV", "dev"}], stderr_to_stdout: true)
  end

  @doc """
  Each line of the `ignore:` list of `unused/0` in mix.exs, as `{entry, reason}`: the reason is the comment on the lines
  right above the entry, or nil when the line above is no comment.
  """
  def unused_list do
    [_before, rest] = String.split(File.read!("mix.exs"), "defp unused do", parts: 2)
    [_before, list] = String.split(rest, "ignore: [", parts: 2)
    [list, _after] = String.split(list, ~r/^\s*\]$/m, parts: 2)

    list
    |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.chunk_while([], &reason_chunk/2, &{:cont, &1})
    |> Enum.filter(&match?({_entry, _reason}, &1))
  end

  defp reason_chunk("#" <> comment, comments), do: {:cont, [String.trim(comment) | comments]}

  defp reason_chunk(entry, []), do: {:cont, {String.trim_trailing(entry, ","), nil}, []}

  defp reason_chunk(entry, comments),
    do:
      {:cont, {String.trim_trailing(entry, ","), comments |> Enum.reverse() |> Enum.join(" ")},
       []}

  @doc "True when mix_unused fails the build on its messages (the same rule as `Mix.Tasks.Compile.Unused`)."
  def unused_fails?(config) do
    config.severity == :error or (config.severity == :warning and config.warnings_as_errors)
  end
end
