defmodule Conductor.Core.Lifecycle.Transitions.DraftToBuild do
  @moduledoc "Moves a Card from Draft to Build (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.SpecValid

  @impl true
  def from, do: :draft

  # shortcut: [sc-0f9566ea] no NoBlockers Check yet; the upgrade path is conductor#122
  @impl true
  def checks, do: [MovedIntoBuild, SpecValid]
end
