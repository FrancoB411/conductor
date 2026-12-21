defmodule Conductor.Runtime.StateKeeper.CardTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the tables of the Facts of a Card: the `session_ends` table, the
  end of each Engineer session of a Card (conductor#117; `Storage.SessionEnd` states its bound), and the jobs of a Card
  in Oban's jobs table. Only the StateKeeper calls it, so the StateKeeper stays the one owner of the tables
  (guides/architecture/boundary.md, rule 11).

  The StateKeeper keeps no copy of a Card's Facts: it reads each Card from Gitea after a start (conductor#545). The job
  queue holds each request to run a Check again in the args of the request's fix job (`requests/1`), so the StateKeeper
  rebuilds the request from there.

  shortcut: [sc-28b9b518] the card_states table stays for a RollBack; the upgrade path is conductor#546

  When a Card steps into Done, `delete_jobs/1` deletes the Card's jobs that ran, and later the jobs of the Done Card
  that ran since, such as the Stop Command that Done picked (conductor#196). Oban owns its jobs table
  (guides/architecture/capacity.md, rule 3), so `ObanUniqueJob.Remover` deletes and reads the jobs through Oban.
  """

  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.SessionEnd, as: SessionEndRow

  @typedoc "The end of one session of a Card's Engineer."
  @type session_end :: SessionEnd.t()

  @doc """
  The requests to run a Check again of `card`, as `RunAgain` Facts, from the args of the Card's stored fix jobs
  (`ObanUniqueJob.Remover.requests/1`, conductor#545): the newest request of each Check. A job names its Check by the
  name that a request names, so a name of no Check gives no Fact.
  """
  @spec requests(String.t()) :: [RunAgain.t()]
  def requests(card),
    do:
      for(
        {name, at} <- Remover.requests(card),
        {at, ""} <- [Integer.parse(at)],
        {:ok, fact} <- [RunAgain.new(card, name, at)],
        do: fact
      )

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
end
