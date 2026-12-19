defmodule Conductor.Runtime.Storage.MergeTime do
  @moduledoc """
  The merge history of one pull request of a Card, one row of the `merge_times` table (conductor#94): the Card, whether
  the Card is reversible (no `change/irreversible` label), the time the StateKeeper first saw the Card in Build or
  Review (`build_at`), the time since its CI is green in Review (`green_at`, nil while it is not green), and the time of
  its merge (`merged_at`, nil while it is open). The StateKeeper writes each time at the Clock Fact that first sees it,
  so it keeps the green time over a restart. Only the merge time budget (`Conductor.Core.Stops.merge_budget/1`) reads
  it: the Performance measures read the merges from Gitea (conductor#581). Only the StateKeeper calls `Repo` for this
  table (guides/architecture/boundary.md, rule 11).

  shortcut: [sc-581d4e7a] the columns `title` and `deploy_failed` stay, unwritten, and no measure reads `build_at`, for
  the old code of a blue and green deploy (guides/architecture/changing-code.md); the upgrade path is the Contract Card
  that drops them, conductor#581

  **Bound:** one open row for each open Card in Build or Review (a unique index), and the 100 newest merges of each
  kind, reversible and irreversible. Each row is under 300 bytes, so the table holds about 210 rows, under 100 KB,
  after any number of Card runs (guides/architecture/capacity.md).

  **Remover:** the StateKeeper deletes the older merges of a kind each time it records a merge of that kind
  (`StateKeeper.MergeTable`), and the open row of a Card that left Build and Review with no merge.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "merge_times" do
    field :card, :string
    field :title, :string
    field :reversible, :boolean, default: true
    field :build_at, :utc_datetime
    field :green_at, :utc_datetime
    field :merged_at, :utc_datetime
    field :deploy_failed, :boolean, default: false
  end
end
