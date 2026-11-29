defmodule Conductor.Core.Lifecycle.Transitions.BuildToReview do
  @moduledoc "Moves a Card from Build to Review (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.CheckSteps.PullRequestOpen

  @impl true
  def from, do: :build

  # shortcut: one CheckStep, the walking skeleton; each later card adds the CheckSteps of card-lifecycle.md
  @impl true
  def check_steps, do: [PullRequestOpen]
end
