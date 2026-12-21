defmodule Conductor.Runtime.Storage.Repo do
  @moduledoc """
  The Ecto repository of Conductor's SQLite database.

  The Runtime boundary exports no `Repo`: only the StateKeeper, which a later Card builds inside Runtime, and Oban
  for its own jobs table call it (guides/architecture/boundary.md, rule 11).

  The database also holds two tables that Ecto and SQLite own, not Conductor.

  **Bound:** `schema_migrations` holds one row for each migration file of priv/repo/migrations (6 rows on Fri
  2026-12-04); `sqlite_sequence` holds one row for each table with an auto-increment key. Each grows with the code, not
  with Card runs, so each holds under 100 rows after 1,000 Card runs (guides/architecture/capacity.md).

  **Remover:** none: each row stays while its migration or its table stays.

  **Home:** Conductor's own record: Ecto writes `schema_migrations` from the migration files, and SQLite writes
  `sqlite_sequence` (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Repo,
    otp_app: :conductor,
    adapter: Ecto.Adapters.SQLite3

  @doc """
  The result of `job`, or `none` when the test sandbox has no owner (conductor#336). Only the sandbox pool of the tests
  raises `DBConnection.OwnershipError`, so in production `job` runs and raises as before. Between two tests no test
  owns the sandbox: a StateKeeper that restarts there would crash again at each restart in its first read, and its
  supervisors would stop the whole app, this Repo too.
  """
  @spec unless_unowned(result, (-> result)) :: result when result: term()
  def unless_unowned(none, job) do
    job.()
  rescue
    DBConnection.OwnershipError -> none
  end
end
