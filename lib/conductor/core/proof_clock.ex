defmodule Conductor.Core.ProofClock do
  @moduledoc "Proof for conductor#5: a Core module reads the system clock. Removed before merge."

  @spec stamp() :: DateTime.t()
  def stamp, do: DateTime.utc_now()
end
