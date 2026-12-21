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

  A change of the Card's text after a failed review of the newest commit is a request to run `CodeReviewPassed` again
  too (conductor#651), at the time of the change: the Card's `updated_at`, in Unix seconds. The review names the digest
  of the Card text that it read (`spec`), so the walk sees the change with no Fact of its own, and the review that
  answers it reads the new text and ends it. A change after a pass, or after a `stop`, asks for nothing: a later round
  can only shrink the blocking set, and a `stop` waits for the Owner.

  A stop at `MasterCurrent` runs its fix only on a request to run it again: with no request, the merge queue gives the
  update in the Card's turn (conductor#548).
  """

  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  @doc """
  The time of the newest request to run `check` again that no review answered, or nil. For `CodeReviewPassed`, a change
  of the Card's text after a failed review of the newest commit is such a request (conductor#651).
  """
  @spec again(module(), map()) :: String.t() | nil
  def again(CodeReviewPassed, facts), do: requested(facts) || amended(facts)
  def again(check, facts), do: get_in(facts, [:run_again, check])

  # The request of the Owner or the TechLead to run CodeReviewPassed again that no review answered, or nil.
  defp requested(%{code_review: %{again: at}, run_again: %{CodeReviewPassed => at}}), do: nil
  defp requested(facts), do: get_in(facts, [:run_again, CodeReviewPassed])

  # The time of the change of the Card's text after the failed review of the newest commit, or nil (conductor#651).
  defp amended(%{
         code_review: %CodeReview{commit: head, verdict: "fail", spec: spec},
         pull_request: %{head: head},
         card: %{body: body, updated_at: updated_at}
       })
       when is_binary(spec) and is_binary(updated_at) do
    with false <- CodeReview.spec_digest(body) == spec,
         {:ok, at, _offset} <- DateTime.from_iso8601(updated_at) do
      Integer.to_string(DateTime.to_unix(at))
    else
      _same_or_no_time -> nil
    end
  end

  defp amended(_facts), do: nil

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

  # The request to run CodeReviewPassed again that the newest review answered, or nil.
  defp answered(facts), do: facts[:code_review] && facts.code_review.again
end
