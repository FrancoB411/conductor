defmodule Conductor.Core.Facts.CodeReview do
  @moduledoc """
  A Fact the GitHost Sensor reads: the newest code review of a Card, from the marker of its review comment
  (conductor#165; guides/architecture/validation-and-review.md, section 5). It names the commit that the review read,
  its round (1 for the first review of the Card), its blocking rows, and its verdict: `pass`, `fail` while fix tries
  are left, or `stop` when the third review still blocks. The StateKeeper keeps it as the Card's `:code_review` Fact.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          commit: String.t(),
          round: pos_integer(),
          blocking: [String.t()],
          verdict: String.t()
        }

  @enforce_keys [:card, :commit, :round, :verdict]
  defstruct [:card, :commit, :round, :verdict, blocking: []]
end
