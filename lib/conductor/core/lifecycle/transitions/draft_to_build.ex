defmodule Conductor.Core.Lifecycle.Transitions.DraftToBuild do
  @moduledoc "Moves a Card from Draft to Build (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.CheckSteps.MovedIntoBuild

  @impl true
  def from, do: :draft

  # shortcut: one CheckStep, the walking skeleton; each later card adds the CheckSteps of card-lifecycle.md
  @impl true
  def check_steps, do: [MovedIntoBuild]
end
