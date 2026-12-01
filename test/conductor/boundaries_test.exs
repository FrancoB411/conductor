defmodule Conductor.Boundaries.DeclareTest do
  @moduledoc """
  `use Conductor.Boundaries.Declare, opts` gives `use Boundary, opts` in a build that holds the `boundary` library
  (lib/conductor/boundaries.ex).
  """

  use ExUnit.Case, async: true

  alias Conductor.Boundaries.Declare

  # The env requires Declare, as `use` does, so the expansion runs the macro in the test.
  test "the macro gives use Boundary with the same options" do
    env = %{__ENV__ | requires: [Declare | __ENV__.requires]}
    opts = [deps: [Conductor.Core], exports: []]

    block = Macro.expand_once(quote(do: Declare.__using__(unquote(opts))), env)

    assert Macro.to_string(block) == Macro.to_string(quote(do: use(Boundary, unquote(opts))))
  end
end
