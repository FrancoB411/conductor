defmodule Conductor.Core.ProofLoopB do
  @moduledoc "Proof for conductor#5: B calls A, and A needs B at compile time. Removed before merge."

  @doc "One, as a macro, so its caller depends on this module at compile time."
  defmacro one, do: 1

  @spec twice() :: integer()
  def twice, do: 2 * Conductor.Core.ProofLoopA.value()
end
