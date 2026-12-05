defmodule Conductor.Core.Facts.ReviewScores do
  @moduledoc """
  A Fact the GitHost Sensor reads: the Score row of each code review of a Card, from the review comments that
  Conductor wrote on it (conductor#210; guides/architecture/validation-and-review.md, section 5). Each row names the
  reviewed commit, the round, the Score from 1 to 10 and its reason. The StateKeeper records each new row at the time
  of the next `Clock` Fact, and once a week ranks the rows of the week into the TechLead's refactor list
  (`Conductor.Core.RefactorList`). It is no Fact of the Card's walk: no Check reads it.
  """

  @typedoc "The Score row of one code review."
  @type score :: %{
          commit: String.t(),
          round: pos_integer(),
          score: 1..10,
          reason: String.t()
        }

  @type t :: %__MODULE__{card: String.t(), scores: [score()]}

  @enforce_keys [:card]
  defstruct [:card, scores: []]
end
