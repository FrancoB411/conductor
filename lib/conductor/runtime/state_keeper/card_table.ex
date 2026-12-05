defmodule Conductor.Runtime.StateKeeper.CardTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the tables of the Facts of a Card: the `card_states` table
  (docs/decisions/0011-facts-in-sqlite.md), and the `session_ends` table, the end of each Engineer session of a Card
  (conductor#117; `Storage.SessionEnd` states its bound). Only the StateKeeper calls it, so the StateKeeper stays the
  one owner of the tables (guides/architecture/boundary.md, rule 11).

  The ends of the sessions have a table of their own, not a key of `card_states`: a RollBack starts the old code on the
  database, and the old code cannot read a key of `card_states` that it does not know.

  When a Card steps into Done, its row and its jobs that ran go in one transaction. Later, `delete_jobs/1` deletes the
  jobs of the Done Card that ran since, such as the Stop Command that Done picked (conductor#196). Oban owns its jobs
  table (guides/architecture/capacity.md, rule 3), so `ObanUniqueJob.Remover` deletes the jobs through Oban.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.SessionEnd, as: SessionEndRow

  @typedoc "The end of one session of a Card's Engineer."
  @type session_end :: SessionEnd.t()

  @doc "The saved Facts of each open Card, by Card."
  @spec all() :: %{String.t() => map()}
  def all, do: Map.new(Repo.all(CardState), &{&1.card, CardState.facts(&1)})

  @doc "Saves `facts` as the row of `card`."
  @spec save(String.t(), map()) :: :ok
  def save(card, facts) do
    Repo.insert!(CardState.new(card, facts),
      on_conflict: {:replace, [:facts, :updated_at]},
      conflict_target: :card
    )

    :ok
  end

  @doc """
  Deletes the row of `card`, a Card in Done. A Card with no row yet is fine: it reached Done before its first save.
  When `step_in?` (the Card's step into Done), its jobs that ran go too, in the same transaction. The Commands that
  Done picks wait to run then, so `delete_jobs/1` deletes them later.
  """
  @spec delete_done(String.t(), boolean()) :: :ok
  def delete_done(card, step_in?) do
    {:ok, _deleted} =
      Repo.transaction(fn ->
        if step_in?, do: Remover.delete_ran(card)
        Repo.delete!(%CardState{card: card}, allow_stale: true)
      end)

    :ok
  end

  @doc """
  Deletes the jobs of `card`, a Done Card, that ran. Gives `:waiting` while a job of the Card has still to run, and
  `:none` when the Card has no job left.
  """
  @spec delete_jobs(String.t()) :: :waiting | :none
  def delete_jobs(card), do: Remover.delete_ran(card)

  @doc "Records `fact`, the end of one session of its Card's Engineer."
  @spec record_session_end(session_end()) :: :ok
  def record_session_end(%SessionEnd{} = fact) do
    tokens = fact.tokens || %{}

    Repo.insert!(%SessionEndRow{
      card: fact.card,
      exit_code: fact.exit_code,
      started_at: fact.started_at,
      ended_at: fact.ended_at,
      input_tokens: tokens[:input],
      cache_write_tokens: tokens[:cache_write],
      output_tokens: tokens[:output],
      cache_read_tokens: tokens[:cache_read]
    })

    :ok
  end

  @doc "The ends of the sessions of the Engineer of `card`, the oldest first."
  @spec session_ends(String.t()) :: [session_end()]
  def session_ends(card) do
    from(row in SessionEndRow, where: row.card == ^card, order_by: [row.ended_at, row.id])
    |> Repo.all()
    |> Enum.map(&session_end/1)
  end

  defp session_end(row),
    do: %SessionEnd{
      card: row.card,
      exit_code: row.exit_code,
      started_at: row.started_at,
      ended_at: row.ended_at,
      tokens: tokens(row)
    }

  defp tokens(%SessionEndRow{input_tokens: nil}), do: nil

  defp tokens(row),
    do: %{
      input: row.input_tokens,
      cache_write: row.cache_write_tokens,
      output: row.output_tokens,
      cache_read: row.cache_read_tokens
    }
end
