defmodule Conductor.Runtime.StateKeeper.RefusalTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `refusals` table: each refusal by the AI Coding Tool's own
  guard of a call that its Card names (conductor#222; `Storage.Refusal` states its bound). Only the StateKeeper and
  its helpers call it, so the StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  No function raises: a failed read or write gives `:error` and one error line in the log (`StateKeeper.Safely`).
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Facts.Refusal
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Refusal, as: Row
  alias Conductor.Runtime.Storage.Repo

  @doc """
  Records `refusal`, with its line and its commit: `:recorded`, or `:repeat` when the table holds the same call on the
  same commit of the Card already.
  """
  @spec record(Refusal.t()) :: :recorded | :repeat | :error
  def record(%Refusal{} = refusal) do
    row = %Row{
      card: refusal.card,
      commit: refusal.commit,
      tool: refusal.tool,
      command: refusal.command,
      reason: refusal.reason,
      line: refusal.line,
      refused_at: refusal.at
    }

    case Safely.run("record a refusal of #{refusal.card}", fn ->
           Repo.insert!(row, on_conflict: :nothing, conflict_target: [:card, :commit, :command])
         end) do
      {:ok, %Row{id: nil}} -> :repeat
      {:ok, %Row{}} -> :recorded
      :error -> :error
    end
  end

  @doc "The newest refusal that no prompt answered of each Card that has one, by Card."
  @spec waiting() :: {:ok, %{String.t() => Refusal.t()}} | :error
  def waiting do
    Safely.run("read the refusals", fn ->
      from(row in Row, where: is_nil(row.answered_at), order_by: [row.refused_at, row.id])
      |> Repo.all()
      |> Map.new(&{&1.card, fact(&1)})
    end)
  end

  @doc "Marks each refusal of `card` that waits as answered at `at`, in Unix seconds."
  @spec answer(String.t(), integer()) :: :ok | :error
  def answer(card, at) do
    result =
      Safely.run("answer the refusals of #{card}", fn ->
        Repo.update_all(from(row in Row, where: row.card == ^card and is_nil(row.answered_at)),
          set: [answered_at: at]
        )
      end)

    if result == :error, do: :error, else: :ok
  end

  defp fact(row),
    do: %Refusal{
      card: row.card,
      tool: row.tool,
      command: row.command,
      reason: row.reason,
      at: row.refused_at,
      line: row.line,
      commit: row.commit
    }
end
