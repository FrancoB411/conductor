defmodule Conductor.Core.Lifecycle.Transitions.BuildToReview do
  @moduledoc "Moves a Card from Build to Review (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.EpicTestMatchesFeature
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.PullRequestOpen
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  @impl true
  def from, do: :build

  # A Card goes to Review only when CI passed on the newest commit of its pull request (conductor#20). While CI runs,
  # the walk stops at CIEnded, which has no fix, so Conductor waits; a red CI stops it at CIGreen (conductor#66). A
  # failed code review of the newest commit keeps the Card in Build (conductor#165). A Card of an Epic waits in Build
  # until its Epic test holds the Epic's newest Feature (conductor#201). A green branch behind master stops the walk at
  # MasterCurrent, whose fix updates the branch, so CI runs on the newest master (conductor#49). It comes after CIGreen:
  # a red CI goes to the Engineer first, and an Engineer at work gets no update between its pushes.
  # shortcut: [sc-a832c387] five Checks, the walking skeleton; the upgrade path is conductor#122
  @impl true
  def checks,
    do: [
      PullRequestOpen,
      ReviewNotFailed,
      EpicTestMatchesFeature,
      CIEnded,
      CIGreen,
      MasterCurrent
    ]
end
