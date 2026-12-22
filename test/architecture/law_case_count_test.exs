defmodule Conductor.Architecture.LawCaseCountTest do
  @moduledoc """
  Each law reads its case count from one function (conductor#613). The test fails each `check all` of `test/laws/`
  whose `max_runs` is no call of `LawCases.max_runs/1`. `Conductor.LawCases` gives the rule of the count.
  """
  use ExUnit.Case, async: true

  alias Conductor.LawCases

  doctest LawCases, only: [max_runs: 2]

  test "a number in LAW_CASES is the case count, and any other text is not (conductor#703)" do
    assert LawCases.max_runs(100, "50000") == 50_000
    assert LawCases.summary("50000") == "LAW_CASES=50000: each law runs 50000 cases."

    for text <- ["", "0", "-5", "50k", "pr"] do
      assert LawCases.max_runs(2_000, text) == 200
      assert LawCases.summary(text) == "LAW_CASES=#{text}: each law runs at most 200 cases."
    end
  end

  test "each check all of test/laws/ reads its case count from LawCases.max_runs/1" do
    files = Path.wildcard("test/laws/**/*.{ex,exs}")
    assert files != []

    breaks = Enum.flat_map(files, &breaks(File.read!(&1), &1))

    assert breaks == [],
           "Each law reads its case count from LawCases.max_runs/1 (conductor#613). Write " <>
             "`max_runs: LawCases.max_runs(<full count>)` in each `check all`:\n" <>
             Enum.join(breaks, "\n")
  end

  test "a literal count, a module attribute and no count break the rule, and LawCases.max_runs/1 keeps it" do
    source = """
    defmodule Conductor.Laws.Fixture do
      @n 500
      property "a" do
        check all(x <- integer(), max_runs: 2_000) do
          assert x
        end
      end
      property "b" do
        check all(x <- integer(), max_runs: @n), do: assert(x)
      end
      property "c" do
        check all(x <- integer()) do
          assert x
        end
      end
      property "d" do
        check all(x <- integer(), max_runs: LawCases.max_runs(2_000)), do: assert(x)
      end
      property "e" do
        check all(x <- integer(), max_runs: Conductor.LawCases.max_runs(100)), do: assert(x)
      end
    end
    """

    assert breaks(source, "fixture.exs") == [
             "fixture.exs:4: max_runs: 2000",
             "fixture.exs:9: max_runs: @n",
             "fixture.exs:12: no max_runs"
           ]
  end

  # One line for each `check all` of `source` whose max_runs is no call of LawCases.max_runs/1.
  defp breaks(source, path) do
    {_ast, breaks} =
      source
      |> Code.string_to_quoted!()
      |> Macro.prewalk([], fn
        {:check, meta, [{:all, _, args} | _]} = node, acc ->
          {node, acc ++ check_break(path, meta[:line], options(args))}

        node, acc ->
          {node, acc}
      end)

    breaks
  end

  defp options(args) do
    case List.last(args) do
      [{key, _value} | _] = options when is_atom(key) -> options
      _generator -> []
    end
  end

  defp check_break(path, line, options) do
    case Keyword.fetch(options, :max_runs) do
      :error ->
        ["#{path}:#{line}: no max_runs"]

      {:ok, value} ->
        if law_cases?(value),
          do: [],
          else: ["#{path}:#{line}: max_runs: #{Macro.to_string(value)}"]
    end
  end

  defp law_cases?({{:., _, [{:__aliases__, _, aliases}, :max_runs]}, _, [_full]}),
    do: List.last(aliases) == :LawCases

  defp law_cases?(_value), do: false
end
