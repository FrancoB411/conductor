defmodule Conductor.CardTextCheck do
  @moduledoc """
  A Check of the tests that reads one Fact of text with line ends, the Card text (conductor#71). No Check of
  lib/ reads such a Fact yet, so the scenario of the Fingerprinter hashes the Facts of this one.
  """

  # It gives the callbacks of Conductor.Core.Lifecycle.CheckTemplate, and does not name the behaviour: Core keeps the
  # behaviour to itself (lib/conductor/core_modules.ex).

  @doc "The Facts it reads."
  def facts, do: [:card_text]

  @doc "Its result for `facts`."
  def check(%{card_text: text}) when byte_size(text) > 0, do: :pass
  def check(_facts), do: :fail

  @doc "No Command fixes it."
  def fix, do: nil
end
