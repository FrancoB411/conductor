defmodule Conductor.Core.Lifecycle.ReviewAgain do
  @moduledoc """
  The requests to run a Check again that the walk reads (conductor#204), with the one rule that joins two Checks
  (conductor#473; guides/architecture/card-lifecycle.md, "Run a Check Again").

  A failed review with fix tries left stops the Card at `ReviewNotFailed`, in Build: it is the result of
  `CodeReviewPassed`. A request to run `CodeReviewPassed` again that no review answered yet sets that review aside: the
  walk stops at `CodeReviewPassed`'s fix, the review of the newest commit, keyed with the time of the request. A review
  that ran for the request names its time (`Conductor.Core.Facts.CodeReview`), and ends it, whichever Fact came first.
  A failed answer stops the Card at `ReviewNotFailed` again, keyed with that time, so its Engineer gets one more Fresh
  Start.

  A stop at `MasterCurrent` runs its fix only on a request to run it again: with no request, the merge queue gives the
  update in the Card's turn (conductor#548).

  After a restart, the code review is unread until the GitHost Sensor reads it again (conductor#630): a stop at a Check
  of the review then holds the Card at the Stage of its column, with no fix (`held/3`).
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  @doc "The time of the newest request to run `check` again that no review answered, or nil."
  @spec again(module(), map()) :: String.t() | nil
  def again(CodeReviewPassed, %{code_review: %{again: at}, run_again: %{CodeReviewPassed => at}}),
    do: nil

  def again(check, facts), do: get_in(facts, [:run_again, check])

  @doc """
  The Check whose fix runs when the walk stops at `check`, with the time that keys that fix once more, or nil:
  `CodeReviewPassed` for a stop at `ReviewNotFailed` while a request to run it again waits, and `check` itself for any
  other stop.
  """
  @spec stop(module(), map()) :: {module(), String.t() | nil}
  def stop(ReviewNotFailed, facts) do
    case again(CodeReviewPassed, facts) do
      nil -> {ReviewNotFailed, again(ReviewNotFailed, facts) || answered(facts)}
      at -> {CodeReviewPassed, at}
    end
  end

  def stop(check, facts), do: {check, again(check, facts)}

  @doc """
  True when a stop at `check`, with `at` the time of the request to run it again or nil, leaves its fix to the merge
  queue: a stop at `MasterCurrent` with no request (conductor#548).
  """
  @spec queued?(module(), String.t() | nil) :: boolean()
  def queued?(MasterCurrent, nil), do: true
  def queued?(_check, _at), do: false

  @doc """
  The stop of a walk at `check` of `transition`, a Check of the code review, while the review is unread after a restart
  (conductor#630). The Card keeps the Stage of its column: Review for a Card in Review, else the Stage of
  `transition`. It names no fix, so a restart moves no Card (conductor#40), and runs no review and no merge before the
  GitHost Sensor reads the review.
  """
  @spec held(module(), module(), map()) :: map()
  def held(transition, check, facts) do
    stage =
      if facts[:column] in CommandPicker.columns(:review, :review),
        do: :review,
        else: transition.from()

    %{stage: stage, fix: nil, fingerprint: nil, check: check}
  end

  # The request to run CodeReviewPassed again that the newest review answered, or nil.
  defp answered(facts), do: facts[:code_review] && facts.code_review.again
end
