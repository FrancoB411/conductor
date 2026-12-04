defmodule Conductor.Core.Lifecycle.Transitions.DraftToBuild do
  @moduledoc "Moves a Card from Draft to Build (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.CheckSteps.MovedIntoBuild

  @impl true
  def from, do: :draft

  # shortcut: [sc-0f9566ea] one CheckStep, the walking skeleton; the upgrade path is conductor#122
  @impl true
  def check_steps, do: [MovedIntoBuild]
end
