defmodule Conductor.Runtime.Storage.Action do
  @moduledoc """
  One entry of the Action log, one row of the `actions` table (conductor#59): the Card of a Command that ObanUniqueJob
  ran (or another key, such as `roadmap` or an Account), the Command, its Reason, its result (`done`, `failed: <why>` or
  `stopped: <why>`), and the time of the last Clock Fact at the run. The StateKeeper also writes rows of its own, which no
  Command gives: `read_to_do` (conductor#275) and `capacity_fell_back` (conductor#669). Only the StateKeeper calls `Repo` for this table
  (guides/architecture/boundary.md, rule 11).

  **Bound:** about 30 entries for each Card run, at about 300 B each. The table keeps the whole log of each open Card,
  and of each closed Card for 30 days after its newest entry. In the worst case 1,000 Cards close within 30 days:
  30,000 rows, about 9 MB. The keys that are not Cards give about 25 entries a day, so 750 rows in 30 days
  (guides/architecture/capacity.md, "The Action Log").

  **Remover:** once a day the StateKeeper deletes every entry of a Card that is not open and whose newest entry is
  older than 30 days, and each entry of a key that is not a Card when it is older than 30 days.

  **Home:** the job queue: Oban holds each done job 30 days with its Reason. The table is a copy, and card
  conductor#636 deletes it (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "actions" do
    field :card, :string
    field :command, :string
    field :reason, :string
    field :result, :string
    field :at, :utc_datetime
  end
end
