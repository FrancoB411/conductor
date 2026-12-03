defmodule Conductor.Test.TokenFiles do
  @moduledoc """
  The tests' Engineer tokens: each one comes from the file that `Conductor.Tokens.write_engineer/1` writes, as the
  Engineer's session reads it. No code of lib/ needs a token without its file, so the helper lives here, not in lib/
  (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Tokens],
    exports: []

  @doc "A new Engineer token of `card` (`<repo>#<n>`), read from the file that Conductor wrote for it."
  @spec engineer(String.t()) :: String.t()
  def engineer(card) do
    :ok = Conductor.Tokens.write_engineer(card)

    :conductor
    |> Application.fetch_env!(Conductor.Tokens)
    |> Keyword.fetch!(:folder)
    |> Path.join(String.replace(card, "#", "-"))
    |> File.read!()
  end
end
