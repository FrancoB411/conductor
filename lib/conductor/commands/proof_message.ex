defmodule Conductor.Commands.ProofMessage do
  @moduledoc "Proof for conductor#5: a Commands module sends a message to another process. Removed before merge."

  @spec notify(pid()) :: :done
  def notify(pid), do: send(pid, :done)
end
