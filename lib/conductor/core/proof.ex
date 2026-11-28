defmodule Conductor.Core.Proof do
  @moduledoc "Proof only: Core calls an Adapter (rule 9)."
  def run, do: Conductor.Adapters.Proof.run()
end
