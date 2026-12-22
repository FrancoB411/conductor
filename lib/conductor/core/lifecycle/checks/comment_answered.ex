defmodule Conductor.Core.Lifecycle.Checks.CommentAnswered do
  @moduledoc """
  Passes when the Card's Engineer answered each Comment of the Owner and the TechLead: it ended the turn that read the
  Comment (conductor#696). So Conductor merges no pull request ahead of a Comment that asks for one more push. It gives
  Wait while Conductor has not typed the Comment yet, and while the turn that read it goes on. No Command fixes the
  wait: NotifyEngineer types the Comment already, and the Engineer ends its turn.

  It passes with no running Engineer, as nobody can answer, and for a merged pull request.

  The walk runs it right before `Reversible` (`Conductor.Core.Lifecycle.Transitions.BuildToReview`): a Card that waits
  here holds no turn of the merge queue. `Conductor.Core.Facts.Unanswered` says which Comments wait.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The Comments that the Engineer has not answered, and the merge of the pull request.
  @impl true
  def facts, do: [:unanswered, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(%{unanswered: %{engineer?: true}}), do: :wait
  def check(_facts), do: :pass

  @impl true
  def fix, do: nil

  # It waits on the Engineer's turn.
  @impl true
  def outside_work?, do: true
end
