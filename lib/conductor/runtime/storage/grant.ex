defmodule Conductor.Runtime.Storage.Grant do
  @moduledoc """
  One grant of the Owner, a Fact of an Account: one row of the `grants` table (guides/architecture/tool-policy.md,
  section 4; conductor#72). It lifts the deny rule `rule` for the Account `account`, for the Card `card` or every Card
  (nil), for `count` more uses, until `expires_at`. `line` is the Owner's line as written, and `via` names where it came
  from: `terminal` (the Owner's own Command) or `tech lead chat` (the TechLead's UserPromptSubmit hook).

  The grant ends at the first of four events, and `ended_why` names it: `count`, `done`, `time` or `withdraw`. Only
  the StateKeeper reads and writes the table (guides/architecture/boundary.md, rule 11).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @derive {Jason.Encoder,
           only: [:id, :account, :rule, :card, :count, :line, :granted_by, :via, :expires_at]}
  schema "grants" do
    field :account, :string
    field :rule, :string
    field :card, :string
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
