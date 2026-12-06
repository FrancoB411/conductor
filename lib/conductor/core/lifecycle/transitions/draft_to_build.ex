defmodule Conductor.Core.Lifecycle.Transitions.DraftToBuild do
  @moduledoc "Moves a Card from Draft to Build (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.Core.Lifecycle.Checks.SpecValid

  @impl true
  def from, do: :draft

  # A Card that waits on an open blocker stays in Draft, so no Engineer starts (conductor#122).
  @impl true
  def checks, do: [MovedIntoBuild, NoBlockers, SpecValid]
end
