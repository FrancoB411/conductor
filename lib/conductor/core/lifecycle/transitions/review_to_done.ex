defmodule Conductor.Core.Lifecycle.Transitions.ReviewToDone do
  @moduledoc "Moves a Card from Review to Done when its pull request is merged (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.CheckSteps.CIGreen
  alias Conductor.Core.Lifecycle.CheckSteps.PullRequestMerged

  @impl true
  def from, do: :review

  # shortcut: two CheckSteps, the walking skeleton; each later card adds the CheckSteps of card-lifecycle.md
  @impl true
  def check_steps, do: [CIGreen, PullRequestMerged]
end
