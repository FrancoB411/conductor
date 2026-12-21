defmodule Conductor.Core.Facts.CodeReview do
  @moduledoc """
  A Fact the GitHost Sensor reads: the newest code review of a Card, from the marker of its review comment
  (conductor#165; guides/architecture/validation-and-review.md, section 5). It names the commit that the review read,
  its round (1 for the first review of the Card), its blocking rows, and its verdict: `pass`, `fail` while fix tries
  are left, or `stop` when the third review still blocks. The StateKeeper keeps it as the Card's `:code_review` Fact.

  `inputs` is the fingerprint of what the review read (`Conductor.Core.CodeReview.inputs/1`): the Card spec, the RULE
  rows and the reviewable diff (conductor#590). ReviewCode carries a pass to a newer commit with the same `inputs`. A
  marker that Conductor wrote before conductor#590 holds a fingerprint with the commit in it, which no later review
  matches.

  A review that ran for a request to run `CodeReviewPassed` again names the time of that request (`again`, conductor#473):
  it answers the request. Any other review has none.

  `rated` names the RULE rows of rated guide sections that missed (conductor#643). They never block, so a reader can
  count the misses of each rule over time.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          commit: String.t(),
          round: pos_integer(),
          blocking: [String.t()],
          verdict: String.t(),
          inputs: String.t() | nil,
          again: String.t() | nil,
          rated: [String.t()]
        }

  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed

  @enforce_keys [:card, :commit, :round, :verdict]
  defstruct [:card, :commit, :round, :verdict, blocking: [], inputs: nil, again: nil, rated: []]

  @doc """
  The requests to run a Check again, `run_again` (a time for each Check), less the request to run `CodeReviewPassed`
  again that `review` answers (conductor#473).
  """
  @spec unanswered(%{module() => String.t()}, t()) :: %{module() => String.t()}
  def unanswered(%{CodeReviewPassed => at} = run_again, %__MODULE__{again: at})
      when is_binary(at),
      do: Map.delete(run_again, CodeReviewPassed)

  def unanswered(run_again, _review), do: run_again
end
