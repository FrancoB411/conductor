defmodule ConductorWebTest do
  @moduledoc "`use ConductorWeb, kind` gives the block of each kind by name, with no dynamic call (conductor#5)."

  use ExUnit.Case, async: true

  @kinds [:router, :controller, :live_view, :live_component, :html, :verified_routes, :channel]

  # The env requires ConductorWeb, as `use` does, so the expansion runs the macro.
  defp expand(kind) do
    env = %{__ENV__ | requires: [ConductorWeb | __ENV__.requires]}
    Macro.expand_once(quote(do: ConductorWeb.__using__(unquote(kind))), env)
  end

  test "each kind gives its own block" do
    blocks = Enum.map(@kinds, &expand/1)

    for {kind, block} <- Enum.zip(@kinds, blocks),
        do:
          refute(
            match?({{:., _, [ConductorWeb, :__using__]}, _, _}, block),
            "#{kind} gave no block"
          )

    assert blocks |> Enum.uniq() |> length() == length(@kinds)
  end

  test "an unknown kind fails" do
    assert_raise FunctionClauseError, fn -> expand(:unknown) end
  end
end
