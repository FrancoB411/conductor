defmodule Conductor.Runtime.ProofApply do
  @moduledoc "Proof for conductor#5: a Runtime module calls apply/3. Removed before merge."

  @spec run(module(), atom()) :: term()
  def run(module, function), do: apply(module, function, [])
end
