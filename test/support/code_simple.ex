defmodule Conductor.CodeSimple do
  @moduledoc """
  The fixtures and the repo's own settings for the checks that keep the code simple (conductor#23;
  guides/architecture/changing-code.md, "How Conductor Keeps the Code Simple").

  Each test runs a check with the settings in `.credo.exs` or `mix.exs`, so a change to those settings changes the test.
  """

  alias MixUnused.Meta

  @doc "The settings of `check` in the `enabled:` list of `.credo.exs`."
  def credo_params(check) do
    {%{configs: [config | _]}, _binding} = Code.eval_file(".credo.exs")
    {^check, params} = List.keyfind(config.checks.enabled, check, 0)
    params
  end

  @doc "A module in lib/conductor/ and a second module that copies its function body."
  def copied_sources do
    [
      {copy_of_body("Conductor.Original"), "lib/conductor/original.ex"},
      {copy_of_body("Conductor.Copy"), "lib/conductor/copy.ex"}
    ]
  end

  defp copy_of_body(module) do
    """
    defmodule #{module} do
      def total(cards) do
        cards
        |> Enum.filter(fn card -> card.column == "Build" and card.pull_request != nil end)
        |> Enum.map(fn card -> {card.id, card.pull_request.number, card.pull_request.ci} end)
        |> Enum.sort_by(fn {id, number, _ci} -> {number, id} end)
        |> Enum.reduce(%{}, fn {id, number, ci}, acc -> Map.put(acc, id, {number, ci}) end)
      end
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
