defmodule Conductor.Core.Facts.CodeReview do
  @moduledoc """
  A Fact the GitHost Sensor reads: the newest code review of a Card, from the marker of its review comment
  (conductor#165; guides/architecture/validation-and-review.md, section 5). It names the commit that the review read,
  its round (the count of the Card's reviewed commits, conductor#707), its blocking rows, and its verdict: `pass`,
  `fail` while fix tries are left, or `stop` when the review of the third commit still blocks. The StateKeeper keeps it
  as the Card's `:code_review` Fact.

  `inputs` is the fingerprint of what the review read (`Conductor.Core.CodeReview.inputs/1`): the Card spec and the
  pull request's own change (conductor#590, conductor#651). ReviewCode carries a pass to a newer commit with the same
  `inputs`. A marker that Conductor wrote before conductor#651 holds a fingerprint with the RULE rows and the line
  numbers in it, which no later review matches.

  `spec` is the digest of the Card text that the review read (`spec_digest/1`, conductor#651), or nil for a marker
  written before. A change of the Card's text after a failed review runs the review again
  (`Conductor.Core.Lifecycle.ReviewAgain`). `specs` holds the digest of each Card text that a review of the same
  commit read, so no text gets a second review of that commit (conductor#707).

  A review that ran for a request to run `CodeReviewPassed` again names the key of that request (`again`, conductor#473):
  it answers the request. The key is the time of a person's request, or the digest of the changed Card text
  (conductor#707). Any other review has none.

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
          spec: String.t() | nil,
          specs: [String.t()],
          again: String.t() | nil,
          rated: [String.t()]
        }

  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed

  @enforce_keys [:card, :commit, :round, :verdict]
  defstruct [
    :card,
    :commit,
    :round,
    :verdict,
    blocking: [],
    inputs: nil,
    spec: nil,
    specs: [],
    again: nil,
    rated: []
  ]

  @doc """
  The digest of `card_text`, the Card text that a review reads (conductor#651). The marker of the review records it, so
  a later read of the Card tells whether its text changed since the review.
  """
  @spec spec_digest(String.t()) :: String.t()
  def spec_digest(card_text), do: Fingerprinter.hash(["card-spec", card_text])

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
