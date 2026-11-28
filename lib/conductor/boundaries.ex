defmodule Conductor.Boundaries.Declare do
  @moduledoc """
  `use Conductor.Boundaries.Declare, opts` is `use Boundary, opts` where the `boundary` library is built (dev and
  test), and nothing where it is not (the production build): so `boundary` is a dev and test dependency only, and a
  module of the map compiles in every env.
  """

  defmacro __using__(opts), do: expansion(Code.ensure_loaded?(Boundary), opts)

  @doc false
  @spec expansion(boolean(), keyword()) :: Macro.t()
  def expansion(true, opts) do
    quote do
      use Boundary, unquote(opts)
    end
  end

  def expansion(false, _opts), do: nil
end
