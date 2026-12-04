defmodule Conductor.Core.Lifecycle.Transitions.BuildToReview do
  @moduledoc "Moves a Card from Build to Review (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.CheckSteps.CIEnded
  alias Conductor.Core.Lifecycle.CheckSteps.CIGreen
  alias Conductor.Core.Lifecycle.CheckSteps.PullRequestOpen
  alias Conductor.Core.Lifecycle.CheckSteps.ReviewNotFailed

  @impl true
  def from, do: :build

  # A Card goes to Review only when CI passed on the newest commit of its pull request (conductor#20). While CI runs,
  # the walk stops at CIEnded, which has no fix, so Conductor waits; a red CI stops it at CIGreen (conductor#66). A
  # failed code review of the newest commit keeps the Card in Build (conductor#165).
  # shortcut: [sc-a832c387] four CheckSteps, the walking skeleton; the upgrade path is conductor#122
  @impl true
  def check_steps, do: [PullRequestOpen, ReviewNotFailed, CIEnded, CIGreen]
end
