defmodule Conductor.Runtime.Storage.Grant do
  @moduledoc """
  One grant of the Owner, a Fact of an Account: one row of the `grants` table (guides/architecture/tool-policy.md,
  section 4; conductor#72). It lifts the deny rule `rule` for the Account `account`, for the Card `card` or every Card
  (nil), for `count` more uses, until `expires_at`. A grant of the rule `set_setting` names one runtime Setting
  `setting` and its one value `value` (conductor#336); each other grant holds nil in both. `line` is the Owner's line as written, and `via` names where it came
  from: `terminal` (the Owner's own Command) or `tech lead chat` (the TechLead's UserPromptSubmit hook).

  The grant ends at the first of four events, and `ended_why` names it: `count`, `done`, `time` or `withdraw`. Only
  the StateKeeper reads and writes the table (guides/architecture/boundary.md, rule 11).

  **Bound:** one row of the `grants` table for each grant of the Owner. The table held no row on Fri 2026-12-04. At
  about 5 grants for each Card and 500 bytes each, it holds about 5,000 rows, under 3 MB, after 1,000 Card runs
  (guides/architecture/capacity.md).

  **Remover:** none yet. An ended grant stays as the record of the Owner's word.

  **Home:** Conductor's own record: each grant is a contract between the Owner and Conductor, and no Card holds it
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @derive {Jason.Encoder,
           only: [
             :id,
             :account,
             :rule,
             :card,
             :setting,
             :value,
             :count,
             :line,
             :granted_by,
             :via,
             :expires_at
           ]}
  schema "grants" do
    field :account, :string
    field :rule, :string
    field :card, :string
    field :setting, :string
    field :value, :integer
    field :count, :integer
    field :line, :string
    field :granted_by, :string
    field :via, :string
    field :granted_at, :integer
    field :expires_at, :integer
    field :ended_at, :integer
    field :ended_why, :string
  end
end
