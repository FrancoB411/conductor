defmodule Conductor.Runtime.Storage.Refusal do
  @moduledoc """
  One refusal by the AI Coding Tool's own guard of a call that its Card names, a Fact of the Card: one row of the
  `refusals` table (conductor#222). It holds the refused call, the reason of the guard, the Card's line, the commit of
  the Card's pull request (`""` before it has one), the time of the refusal and the time of the prompt that answered
  it (nil while it waits). Only the StateKeeper reads and writes the table (guides/architecture/boundary.md, rule 11).

  **Bound:** one row for each refused call on each commit of a Card, of at most a few KB. A Card gets a few refusals at
  most. While 50 Cards are open at 10 refusals each, the table holds 500 rows, under 2 MB
  (guides/architecture/capacity.md).

  **Remover:** the StateKeeper deletes the rows of a Card when the Card steps into Done.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "refusals" do
    field :card, :string
    field :commit, :string
    field :tool, :string
    field :command, :string
    field :reason, :string
    field :line, :string
    field :refused_at, :integer
    field :answered_at, :integer
  end
end
