defmodule Conductor.Core.Lifecycle.Checks.ReviewNotFailed do
  @moduledoc """
  Passes unless Conductor's code review failed the newest commit of the Card's pull request with fix tries left
  (conductor#165; guides/architecture/validation-and-review.md, section 5). On a failed review, the Card shows in
  Build, and its fix Command gives the Engineer a Fresh Start that names the review comment (`:fresh_start`). A review
  of an older commit counts for nothing: the Engineer pushed after it. A review whose budget is spent (`stop`) passes
  here, so the Card waits in Build for the Owner (`CodeReviewPassed`, conductor#630). A merged pull request passes
  too: the Owner merged it.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The newest code review, and the newest commit and the merge of the pull request.
  @impl true
  def facts, do: [:code_review, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{code_review: %{commit: head, verdict: "fail"}, pull_request: %{head: head}}),
    do: :fail

  def check(_facts), do: :pass

  @impl true
  def fix, do: :fresh_start

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
