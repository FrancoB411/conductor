defmodule Conductor.Runtime.Storage.SessionState do
  @moduledoc """
  The state of one running AI session from its hooks: one row of the `session_states` table (conductor#121). The key is
  the Card of an Engineer, or `tech-lead`. It holds the fields of a `Conductor.Core.Facts.Engineer` but its tmux
  session, which the `Engineers` Fact gives. Only the StateKeeper reads and writes the table
  (guides/architecture/boundary.md, rule 11), so the state of each session survives a restart of Conductor.

  **Bound:** one row for each running session, of at most a few KB (its `text` is the session's last message, cut to
  4,000 characters). 10 running Engineers and the TechLead hold 11 rows, under 50 KB, after any number of Card runs
  (guides/architecture/capacity.md).

  **Remover:** `StateKeeper.SessionStates` deletes the row of a session whose `SessionEnd` Fact comes, and of each
  session that an `Engineers` Fact no longer names as running.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:session, :string, autogenerate: false}
  schema "session_states" do
    field :hook, :string
    field :at, :integer
    field :text, :string
    field :from, :string
    field :list, :string
    field :seq, :integer
    field :jobs, :integer, default: 0
    field :prompted_at, :integer
  end
end
