defmodule Conductor.Test.TokenFiles do
  @moduledoc """
  The tests' Engineer tokens: a new token of a Card, as `Conductor.Tokens.engineer/1` signs it for the home of the
  Card's Linux user at each start of its Engineer (conductor#107).
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Tokens],
    exports: []

  @doc "A new Engineer token of `card` (`<repo>#<n>`)."
  @spec engineer(String.t()) :: String.t()
  def engineer(card), do: Conductor.Tokens.engineer(card)
end
