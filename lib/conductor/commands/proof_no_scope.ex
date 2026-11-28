defmodule Conductor.Commands.ProofNoScope do
  @moduledoc "Proof of conductor#12: a Command whose public function takes no Scope first. CI must fail at credo."

  use Conductor.Command

  @doc "Takes a Card number and no Scope."
  @spec run(integer()) :: integer()
  def run(card), do: card
end
