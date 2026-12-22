defmodule Conductor.Runtime.Storage.FailedDeploy do
  @moduledoc """
  One Deploy of Conductor that failed, or that a RollBack followed: one row of the `failed_deploys` table
  (conductor#671). It holds the master commit, the failed step (`after the hand-over` for a RollBack), and the time of
  the last Clock Fact when the StateKeeper took it. The change failure rate reads it (`Conductor.Core.Measures`). The
  commit is the key, so the same failure, which the check of Deploy sends at each pass, gives one row. Only the
  StateKeeper writes this table (guides/architecture/boundary.md, rule 11).

  **Bound:** one row of under 200 bytes for each commit that failed its Deploy in the last 30 days. With each of 1,000
  merges failed, the table holds 1,000 rows, under 200 KB (guides/architecture/capacity.md).

  **Remover:** at each write, the StateKeeper deletes the rows older than 30 days (`StateKeeper.FailedDeployTable`).

  **Home:** Conductor's own record: the failed-commit file holds only the last failure, and the next good Deploy
  deletes it (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:commit, :string, autogenerate: false}
  schema "failed_deploys" do
    field :step, :string
    field :at, :utc_datetime
  end
end
