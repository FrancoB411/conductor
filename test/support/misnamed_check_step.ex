defmodule Conductor.MisnamedCheckStep do
  @moduledoc """
  A CheckStep of the tests that reads a Fact it does not name: it names the Card text, and reads the Board column
  (conductor#71). The architecture test gives it to the fingerprint lists check, which must fail and name it.
  """

  # It gives the callbacks of Conductor.Core.Lifecycle.CheckStep, and does not name the behaviour: Core keeps the
  # behaviour to itself (lib/conductor/core_modules.ex).

  @doc "The Facts it reads."
  def facts, do: [:card_text]

  @doc "Its result for `facts`."
  def check(%{column: "Build"}), do: :pass
  def check(_facts), do: :fail

  @doc "No Command fixes it."
  def fix, do: nil
end
