defmodule Conductor.LawTests do
  @moduledoc """
  The tests of the laws, read from their files, and the ExUnit filter of a `mix test` line of PR QA (conductor#613,
  conductor#629). Each test of `test/laws/` and each scenario of conductor#64 has its tags, and `broken?` is true when
  it builds a broken copy. `runs?/2` says whether a `mix test` line runs a test: ExUnit's own filter decides.
  """

  import ExUnit.Assertions

  @doc "Each test of test/laws/ and each scenario of conductor#64, with its tags and whether it builds a broken copy."
  def all do
    exs =
      for file <- ["test/features/conductor_64_test.exs" | Path.wildcard("test/laws/*_test.exs")],
          test <- exs_tests(file),
          do: test

    exs ++ feature_scenarios("test/features/conductor-64.feature")
  end

  @doc """
  True when the `mix test` line in the step text `run` runs the test `test`. The line reads `--only` and `--exclude`
  as ExUnit does: `--only` adds `:test` to the excluded tags.
  """
  def runs?(test, run) do
    [_match, args] =
      Regex.run(~r/mix test ([^"\n]*)/, run) || flunk("no mix test line in: #{run}")

    {opts, _args, _invalid} =
      OptionParser.parse(String.split(args),
        strict: [only: :keep, exclude: :keep, timeout: :integer]
      )

    include = for {:only, tag} <- opts, do: String.to_existing_atom(tag)
    exclude = for {:exclude, tag} <- opts, do: String.to_existing_atom(tag)
    exclude = if include == [], do: exclude, else: [:test | exclude]
    ExUnit.Filters.eval(include, exclude, Map.put(test.tags, :test, true), []) == :ok
  end

  defp exs_tests(file) do
    {:defmodule, _, [_name, [do: {:__block__, _, body}]]} =
      file |> File.read!() |> Code.string_to_quoted!()

    {tests, _module_tags, _tags} = Enum.reduce(body, {[], %{}, %{}}, &read_node/2)
    tests
  end

  # Reads one line of a test module: a module tag, a test tag, or a test with the tags before it.
  defp read_node({:@, _, [{:moduletag, _, [tag]}]}, {tests, module_tags, tags}),
    do: {tests, Map.merge(module_tags, tag_map(tag)), tags}

  defp read_node({:@, _, [{:tag, _, [tag]}]}, {tests, module_tags, tags}),
    do: {tests, module_tags, Map.merge(tags, tag_map(tag))}

  defp read_node({kind, _, [name | _]} = node, {tests, module_tags, tags})
       when kind in [:test, :property] and is_binary(name) do
    test = %{name: name, kind: kind, tags: Map.merge(module_tags, tags), broken?: broken?(node)}
    {[test | tests], module_tags, %{}}
  end

  defp read_node(_node, acc), do: acc

  defp tag_map(tag) when is_atom(tag), do: %{tag => true}
  defp tag_map(tags) when is_list(tags), do: Map.new(tags)

  defp broken?(node) do
    {_node, found} =
      Macro.prewalk(node, false, fn
        {{:., _, [_module, :verify_broken]}, _, _} = call, _found -> {call, true}
        other, found -> {other, found}
      end)

    found
  end

  # The scenarios of a feature file with their tags. The scenario "A broken law fails CI" builds a broken copy: its
  # step calls Laws.verify_broken/2 (test/features/conductor_64_test.exs).
  defp feature_scenarios(file) do
    {scenarios, _tags} =
      file
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reduce({[], %{}}, fn
        "@" <> tags, {scenarios, _tags} ->
          {scenarios, Map.new(String.split(tags, " @"), &{String.to_atom(&1), true})}

        "Scenario: " <> name, {scenarios, tags} ->
          scenario = %{
            name: name,
            kind: :scenario,
            tags: tags,
            broken?: name == "A broken law fails CI"
          }

          {[scenario | scenarios], %{}}

        _line, acc ->
          acc
      end)

    scenarios
  end
end
