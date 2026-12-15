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
  """

  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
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

  # The request to run CodeReviewPassed again that the newest review answered, or nil.
  defp answered(%{code_review: %{again: at}}), do: at
  defp answered(_facts), do: nil
end
