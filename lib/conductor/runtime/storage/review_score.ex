defmodule Conductor.Runtime.Storage.ReviewScore do
  @moduledoc """
  The Score row of one code review, one row of the `review_scores` table (conductor#210): its Card, the reviewed
  commit, the round, the Score from 1 to 10, its reason, the files of the pull request, and the time of the `Clock`
  Fact at which the StateKeeper recorded it. A row is unique by Card, commit and round, so the GitHost Sensor's read of
  the same review on each Poller pass records it once. Only the StateKeeper writes this table
  (guides/architecture/boundary.md, rule 11).

  **Bound:** the rows recorded in the last 56 days. A Card run gets at most 3 reviewed commits, with one row
  each. A row holds a reason of at most about 1,000 characters and a few dozen file paths, so at most about 3 KB. After
  1,000 Card runs, even if all of them fall in the last 56 days, the table holds at most 3,000 rows, about 9 MB (guides/architecture/capacity.md).

  **Remover:** at each weekly pass, the StateKeeper deletes the rows recorded more than 56 days ago
  (`StateKeeper.RefactorTable`). A Card that stays in Build or Review for more than 56 days records its review again,
  as a row of the week of that pass.

  **Home:** Gitea: each review comment on the pull request holds its Score row. The table is a copy, and card
  conductor#636 deletes it (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "review_scores" do
    field :card, :string
    field :commit, :string
    field :round, :integer
    field :score, :integer
    field :reason, :string
    field :files, {:array, :string}
    field :recorded_at, :utc_datetime
  end
end
