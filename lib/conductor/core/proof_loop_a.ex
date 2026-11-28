defmodule Conductor.Core.ProofLoopA do
  @moduledoc "Proof for conductor#5: A needs B at compile time, and B calls A. Removed before merge."

  require Conductor.Core.ProofLoopB

  @spec value() :: integer()
  def value, do: Conductor.Core.ProofLoopB.one()
end
