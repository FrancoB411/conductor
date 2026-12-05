defmodule Conductor.Runtime.StateKeeper.SessionEnds do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `session_ends` table (conductor#117): the end of each
  Engineer session, a Fact of its Card. Only the StateKeeper calls it, so the StateKeeper stays the one owner of the
  table (guides/architecture/boundary.md, rule 11). `Storage.SessionEnd` states the bound of the table.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.SessionEnd, as: Row

  @typedoc "The end of one session of a Card's Engineer."
  @type fact :: SessionEnd.t()

  @doc "Records `fact`, the end of one session of its Card."
  @spec record(SessionEnd.t()) :: :ok
  def record(%SessionEnd{} = fact) do
    tokens = fact.tokens || %{}

    Repo.insert!(%Row{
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

  @doc "The ends of the sessions of `card`, the oldest first."
  @spec of_card(String.t()) :: [SessionEnd.t()]
  def of_card(card) do
    from(row in Row, where: row.card == ^card, order_by: [row.ended_at, row.id])
    |> Repo.all()
    |> Enum.map(&fact/1)
  end

  defp fact(row),
    do: %SessionEnd{
      card: row.card,
      exit_code: row.exit_code,
      started_at: row.started_at,
      ended_at: row.ended_at,
      tokens: tokens(row)
    }

  defp tokens(%Row{input_tokens: nil}), do: nil

  defp tokens(row),
    do: %{
      input: row.input_tokens,
      cache_write: row.cache_write_tokens,
      output: row.output_tokens,
      cache_read: row.cache_read_tokens
    }
end
