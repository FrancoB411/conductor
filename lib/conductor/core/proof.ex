defmodule Conductor.Core.Proof do
  @moduledoc "Proof only: Core calls an Adapter, and an option of the Core boundary hides the call."
  def run, do: Conductor.Adapters.Proof.run()
end
