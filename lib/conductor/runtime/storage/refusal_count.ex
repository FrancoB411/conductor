defmodule Conductor.Runtime.Storage.RefusalCount do
  @moduledoc """
  How often one rule of Conductor refused or warned the sessions of one Role on one day: one row of the `refusals` table
  (conductor#761). It holds the day in UTC, the hook (`pre_tool_use`, `stop` or `post_tool_use`), the rule, the Role and
  the count. It holds no command, no reply and no secret. The Owner decides from it which rules to keep. Only the
  StateKeeper writes this table (guides/architecture/boundary.md, rule 11).

  **Bound:** one row of under 200 bytes for each day, hook, rule and Role. About 40 rules, 2 Roles and 56 days give at
  most 4,480 rows, under 1 MB, however many Cards run (guides/architecture/capacity.md, "The Counts of the Refusals").

  **Remover:** once a day the StateKeeper deletes the rows of each day older than 56 days, as it deletes the old Stops
  (`StateKeeper.StopRecorder`).

  **Home:** Conductor's own record: no Card and no other store holds a refusal
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key false
  schema "refusals" do
    field :day, :date, primary_key: true
    field :hook, :string, primary_key: true
    field :rule, :string, primary_key: true
    field :role, :string, primary_key: true
    field :count, :integer
  end
end
