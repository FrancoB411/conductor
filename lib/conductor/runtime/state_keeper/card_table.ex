defmodule Conductor.Runtime.StateKeeper.CardTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `card_states` table (docs/decisions/0011-facts-in-sqlite.md).
  Only the StateKeeper calls it, so the StateKeeper stays the one owner of the table (guides/architecture/boundary.md,
  rule 11).

  When a Card steps into Done, its row and its jobs that ran go in one transaction. Later, `delete_jobs/1` deletes the
  jobs of the Done Card that ran since, such as the Stop Command that Done picked (conductor#196). Oban owns its jobs
  table (guides/architecture/capacity.md, rule 3), so `ObanUniqueJob.Remover` deletes the jobs through Oban.
  """

  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo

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
end
