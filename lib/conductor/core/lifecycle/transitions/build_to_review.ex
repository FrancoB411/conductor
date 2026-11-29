defmodule Conductor.Core.Lifecycle.Transitions.BuildToReview do
  @moduledoc "Moves a Card from Build to Review (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.CheckSteps.CIGreen
  alias Conductor.Core.Lifecycle.CheckSteps.PullRequestOpen

  @impl true
  def from, do: :build

  # A Card goes to Review only when CI passed on the newest commit of its pull request (conductor#20).
  # shortcut: two CheckSteps, the walking skeleton; each later card adds the CheckSteps of card-lifecycle.md
  @impl true
  def check_steps, do: [PullRequestOpen, CIGreen]
end
