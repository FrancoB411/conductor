defmodule Conductor.Runtime.Storage.GrantUse do
  @moduledoc """
  One use of a grant, a Fact of an Account: one row of the `grant_uses` table (conductor#72). It names the grant, the
  tool and the command that the grant let run, and the time. Only the StateKeeper reads and writes the table
  (guides/architecture/boundary.md, rule 11).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "grant_uses" do
    field :grant_id, :integer
    field :tool, :string
    field :command, :string
    field :used_at, :integer
  end
end
