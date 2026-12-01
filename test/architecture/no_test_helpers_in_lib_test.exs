defmodule Conductor.Architecture.NoTestHelpersInLibTest do
  @moduledoc """
  Production code in `lib/` holds no test helpers: code that only tests call lives in `test/support/`
  (docs/decisions/0016-no-test-helpers-in-lib.md).

  The test runs the analysis of `mix_unused` on the calls that the modules of `lib/` make, with the `unused` list of
  `mix.exs`. It fails on each public function of `lib/` that no other module of `lib/` calls, and names its file and
  line, unless the function is on one of the two lists below. A test or a module of `test/support/` is never a caller.
  """

  use ExUnit.Case, async: true

  # Code calls these functions by name, through a default argument or a behaviour, so `mix_unused` cannot see the call.
  @called_by_name %{
    # The GitHost Adapter calls each function of the Gitea module through `host()`, with no `req_options`.
    {Conductor.Adapters.GitHost.Gitea, :column, 2} => "the GitHost Adapter, through host()",
    {Conductor.Adapters.GitHost.Gitea, :cards_in, 2} => "the GitHost Adapter, through host()",
    {Conductor.Adapters.GitHost.Gitea, :add_label, 3} => "the GitHost Adapter, through host()",
    {Conductor.Adapters.GitHost.Gitea, :move, 3} => "the GitHost Adapter, through host()",
    {Conductor.Adapters.GitHost.Gitea, :pull_request, 2} => "the GitHost Adapter, through host()",
    {Conductor.Adapters.GitHost.Gitea, :merge, 3} => "the GitHost Adapter, through host()",
    # ClaudeCode calls fill/2, the same function with the default folder.
    {Conductor.Prompts, :fill, 3} => "ClaudeCode, as fill/2",
    {Conductor.Authorizer.Policy.Checks, :role, 3} =>
      "the rules of the Authorizer Policy, by name",
    {Conductor.Release, :migrate, 0} => "rel/overlays/bin/migrate, with bin/conductor eval",
    {Conductor.Release, :rollback, 2} => "an operator, with bin/conductor eval",
    {Conductor.Runtime.StateKeeper, :start_link, 1} => "its supervisor",
    {ConductorWeb.Telemetry, :start_link, 1} => "its supervisor",
    # Only its own `__using__/1` calls it. It is not a test helper; a later Card makes it private.
    {Conductor.Boundaries.Declare, :expansion, 2} => "its own __using__/1"
  }

  # Test-only code that was in lib/ before ADR 0016. A Card that touches the file moves the function to test/support/,
  # or gives it a caller in lib/, and deletes its line here.
  @still_test_only MapSet.new([
                     {Conductor.Inputs.Sensors.Board, :read, 1},
                     # Only Sensors.Board.read/1 calls it.
                     {Conductor.Adapters.GitHost, :column, 1},
                     {Conductor.Runtime.EventBus, :subscribe, 0},
                     {Conductor.Runtime.StateKeeper, :stage, 1},
                     {Conductor.Runtime.StateKeeper, :facts, 1},
                     {Conductor.Scope, :for_account, 2},
                     {Conductor.ExampleClient, :version, 2}
                   ])

  test "each public function of lib/ has a caller in lib/, or a reason on a list of this test" do
    found =
      Map.new(lib_hints(), &{&1.details.mfa, "#{Path.relative_to_cwd(&1.file)}:#{&1.position}"})

    known = MapSet.union(MapSet.new(Map.keys(@called_by_name)), @still_test_only)

    new = for {mfa, place} <- found, mfa not in known, do: "#{format(mfa)} (#{place})"

    assert new == [],
           "Only tests call these public functions of lib/. Move each to test/support/, or make it private " <>
             "(docs/decisions/0016-no-test-helpers-in-lib.md):\n" <>
             Enum.join(Enum.sort(new), "\n")

    fixed = for mfa <- known, not Map.has_key?(found, mfa), do: format(mfa)

    assert fixed == [],
           "These functions have a caller in lib/ now, or are gone. Delete their lines from this test:\n" <>
             Enum.join(Enum.sort(fixed), "\n")
  end

  # shortcut: this uses MixUnused.Filter, Analyze and the manifest of its compiler, which mix_unused does not document
  # as public, so a new version of mix_unused (pinned "~> 0.4.1") can break this test; the upgrade path is a check of
  # our own on the call data of the Elixir compiler tracer. The manifest keeps the calls of a module that was deleted
  # until a clean build, so on a dirty build a deleted caller can hide one function.
  defp lib_hints do
    config = MixUnused.Config.build([], Keyword.get(Mix.Project.config(), :unused, []))
    [manifest] = Mix.Tasks.Compile.Unused.manifests()
    {_version, calls} = manifest |> File.read!() |> :erlang.binary_to_term()

    lib =
      for module <- Application.spec(:conductor, :modules), in_lib?(source(module)), do: module

    functions =
      lib
      |> Enum.flat_map(&exports/1)
      |> Map.new()
      |> MixUnused.Filter.reject_matching(config.ignore)

    MixUnused.Analyze.analyze(config.checks, Map.take(calls, lib), functions, config)
  end

  # The public functions of `module`, with no callback of its behaviours, as MixUnused.Exports gives them. The test
  # reads the .beam file of the build: `mix coveralls` in CI loads a cover copy, which has no file for :code.which/1.
  defp exports(module) do
    {:docs_v1, _anno, _language, _format, _module_doc, _meta, docs} =
      Code.fetch_docs(to_string(beam(module)))

    callbacks = callbacks(module)
    file = source(module)

    for {{:function, name, arity}, anno, [signature | _], _doc, meta} <- docs,
        {name, arity} != {:__struct__, 1},
        {name, arity} not in callbacks,
        do: {{module, name, arity}, meta(signature, file, anno, meta)}
  end

  defp meta(signature, file, anno, doc_meta),
    do: %MixUnused.Meta{
      signature: signature,
      file: file,
      line: :erl_anno.line(anno),
      doc_meta: doc_meta
    }

  defp callbacks(module) do
    {:ok, {^module, [attributes: attributes]}} = :beam_lib.chunks(beam(module), [:attributes])

    attributes
    |> Keyword.get_values(:behaviour)
    |> List.flatten()
    |> Enum.flat_map(& &1.behaviour_info(:callbacks))
  end

  defp source(module) do
    case :beam_lib.chunks(beam(module), [:compile_info]) do
      {:ok, {^module, [compile_info: info]}} -> info |> Keyword.get(:source, ~c"") |> to_string()
      _no_beam -> ""
    end
  end

  defp beam(module),
    do: String.to_charlist(Path.join(Mix.Project.compile_path(), "#{module}.beam"))

  defp in_lib?(file), do: String.starts_with?(Path.relative_to_cwd(file), "lib/")

  defp format({module, name, arity}), do: "#{inspect(module)}.#{name}/#{arity}"
end
