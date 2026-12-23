defmodule Conductor.Runtime.StateKeeper.CardTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the tables of the Facts of a Card: the `session_ends` table, the
  end of each Engineer session of a Card (conductor#117; `Storage.SessionEnd` states its bound), and the jobs of a Card
  in Oban's jobs table. Only the StateKeeper calls it, so the StateKeeper stays the one owner of the tables
  (guides/architecture/boundary.md, rule 11).

  The StateKeeper keeps no copy of a Card's Facts: it reads each Card from Gitea after a start (conductor#545). The job
  queue holds each request to run a Check again in the args of the request's fix job (`requests/1`), so the StateKeeper
  rebuilds the request from there. The job queue holds each notice of a Comment too (`unanswered/2`, conductor#696).

  When a Card steps into Done, `delete_jobs/1` deletes the Card's jobs that ran, and later the jobs of the Done Card
  that ran since, such as the Stop Command that Done picked (conductor#196). Oban owns its jobs table
  (guides/architecture/capacity.md, rule 3), so `ObanUniqueJob.Remover` deletes and reads the jobs through Oban.
  """

  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Core.Facts.Unanswered
  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.SessionEnd, as: SessionEndRow

  @typedoc "The end of one session of a Card's Engineer."
  @type session_end :: SessionEnd.t()

  @doc """
  The requests to run a Check again of `card`, as `RunAgain` Facts, from the args of the Card's stored fix jobs
  (`ObanUniqueJob.Remover.requests/1`, conductor#545): the newest request of each Check. A job names its Check by the
  name that a request names, so a name of no Check gives no Fact. A job that a change of the Card's text asked for names
  a digest, not a time, and gives no Fact: the walk finds that change in the Card's Facts (conductor#707).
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
  The Comments of `card` that its Engineer has not answered, as an `Unanswered` Fact, from the notices in the job queue
  and `session`, the saved state of the Engineer's session or nil (conductor#696).
  """
  @spec unanswered(String.t(), map() | nil) :: [Unanswered.t()]
  def unanswered(card, session), do: Unanswered.of_jobs(card, Remover.notices(card), session)

  @doc """
  The new `Unanswered` Fact of a Card when the `Comments` Fact `comments` comes, from `entry`, the StateKeeper's entry
  of the Card or nil (`Unanswered.arrived/4`, conductor#696).
  """
  @spec arrived(map() | nil, %{required(:card) => String.t()}) :: [Unanswered.t()]
  def arrived(nil, _comments), do: []

  def arrived(entry, comments),
    do: Unanswered.arrived(entry.facts, entry.walk, comments, entry.engineer?)

  @doc "The `Unanswered` Fact after one run of a Command (`Unanswered.ran/2`)."
  defdelegate ran(fact, run), to: Unanswered

  @doc "The `Unanswered` Fact after the Engineer ended a turn (`Unanswered.turn_ended/1`)."
  defdelegate turn_ended(fact), to: Unanswered

  @doc "The `Unanswered` Fact after an `Engineers` Fact (`Unanswered.engineer/2`)."
  defdelegate engineer(fact, running?), to: Unanswered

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
