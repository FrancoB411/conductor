defmodule Conductor.Architecture.PagesCallNoStateKeeperTest do
  @moduledoc """
  guides/architecture/boundary.md, rule 7: a page reads Conductor's state through the API and gets each Event from the
  EventBus. It calls no StateKeeper function (conductor#561). The `boundary` compiler cannot keep this rule, because
  the Runtime Boundary exports the StateKeeper and the EventBus together.

  The test parses each `.ex` file under `lib/conductor_web/` and fails on each alias, call or module reference of
  `Conductor.Runtime.StateKeeper` or of a module under it. It names the file and the line. The test reads code only,
  so the word StateKeeper in a string, a doc or a comment passes.
  """

  use ExUnit.Case, async: true

  @forbidden [:Conductor, :Runtime, :StateKeeper]

  test "no page under lib/conductor_web names the StateKeeper in code" do
    assert references(Path.wildcard("lib/conductor_web/**/*.ex")) == []
  end

  @tag :tmp_dir
  test "a page that names the StateKeeper in code fails with its file and line", %{tmp_dir: dir} do
    page = Path.join(dir, "page.ex")

    File.write!(page, ~S'''
    defmodule ConductorWeb.SampleLive do
      @moduledoc "The StateKeeper answers the API, never this page."
      alias Conductor.Runtime
      alias Conductor.Runtime.{EventBus, StateKeeper}
      alias Conductor.Runtime.StateKeeper.Stops, as: OpenStops

      def mount(_params, _session, socket) do
        # The StateKeeper is named here in a comment only.
        EventBus.subscribe("cards")
        StateKeeper.controls()
        Runtime.StateKeeper.ProgressView.rows()
        OpenStops.list()
        Conductor.Runtime.StateKeeper.controls()
        {:ok, socket}
      end
    end
    ''')

    assert references([page]) == [
             "#{page}:4 names Conductor.Runtime.StateKeeper",
             "#{page}:5 names Conductor.Runtime.StateKeeper.Stops",
             "#{page}:10 names Conductor.Runtime.StateKeeper",
             "#{page}:11 names Conductor.Runtime.StateKeeper.ProgressView",
             "#{page}:12 names Conductor.Runtime.StateKeeper.Stops",
             "#{page}:13 names Conductor.Runtime.StateKeeper"
           ]
  end

  # Each reference to the StateKeeper in the files, as "<file>:<line> names <module>". The test expands each alias
  # of the file first, so `StateKeeper.controls()` after `alias Conductor.Runtime.StateKeeper` counts.
  defp references(files) do
    for file <- files,
        ast = Code.string_to_quoted!(File.read!(file), file: file),
        aliases = aliases(ast),
        {line, parts} <- module_names(ast, aliases),
        List.starts_with?(parts, @forbidden),
        uniq: true,
        do: "#{file}:#{line} names #{Enum.join(parts, ".")}"
  end

  # The alias map of the file: the short name of each `alias` to its full parts. The file is one scope here, which
  # is enough for a page.
  defp aliases(ast) do
    {_, map} =
      Macro.prewalk(ast, %{}, fn
        {:alias, _, [{:__aliases__, _, parts} | opts]} = node, map ->
          {node, Map.put(map, short_name(parts, opts), parts)}

        {:alias, _, [{{:., _, [{:__aliases__, _, base}, :{}]}, _, children}]} = node, map ->
          {node,
           Enum.reduce(children, map, fn {:__aliases__, _, parts}, acc ->
             Map.put(acc, List.last(parts), base ++ parts)
           end)}

        node, map ->
          {node, map}
      end)

    map
  end

  defp short_name(_parts, [[as: {:__aliases__, _, [name]}]]), do: name
  defp short_name(parts, _opts), do: List.last(parts)

  # Each module name of the code, with its line and its full parts. The multi-alias form names its children
  # relative to its base, so the walk joins them and does not walk the children again.
  defp module_names(ast, aliases) do
    {_, names} =
      Macro.prewalk(ast, [], fn
        {{:., _, [{:__aliases__, _, base}, :{}]}, meta, children}, acc ->
          names = for {:__aliases__, _, parts} <- children, do: {meta[:line], base ++ parts}
          {nil, Enum.reverse(names, acc)}

        {:__aliases__, meta, [head | rest]} = node, acc ->
          {node, [{meta[:line], Map.get(aliases, head, [head]) ++ rest} | acc]}

        node, acc ->
          {node, acc}
      end)

    Enum.reverse(names)
  end
end
