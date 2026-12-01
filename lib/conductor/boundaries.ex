defmodule Conductor.Boundaries.Declare do
  @moduledoc """
  `use Conductor.Boundaries.Declare, opts` is `use Boundary, opts` where the `boundary` library is built (dev and
  test), and nothing where it is not (the production build): so `boundary` is a dev and test dependency only, and a
  module of the map compiles in every env.
  """

  # The compiler picks one `__using__/1` when it compiles this module, so each build holds only the macro it runs.
  if Code.ensure_loaded?(Boundary) do
    defmacro __using__(opts) do
      quote do
        use Boundary, unquote(opts)
      end
    end
  else
    defmacro __using__(_opts), do: nil
  end
end
