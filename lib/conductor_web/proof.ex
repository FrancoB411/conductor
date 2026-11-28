defmodule ConductorWeb.Proof do
  @moduledoc "Proof only: a page calls a module that Runtime does not export (rule 12)."
  def run, do: Conductor.Runtime.Proof.run()
end
