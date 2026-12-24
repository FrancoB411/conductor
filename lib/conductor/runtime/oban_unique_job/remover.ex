defmodule Conductor.Runtime.ObanUniqueJob.Remover do
  @moduledoc """
  Deletes the jobs of a Done Card from Oban's jobs table, which `Conductor.Runtime.ObanUniqueJob` owns
  (guides/architecture/capacity.md, rule 3). Only the StateKeeper's helper `StateKeeper.CardTable` calls `delete_ran/1`
  (conductor#196; docs/decisions/20261205042153-done-card-jobs-go.md).

  It also reads which Cards have a kept job of one Command (`kept/1`) and the kept starts of each Card's Engineer
  (`starts/0`, conductor#654), for the StateKeeper's helper `StateKeeper.EngineerQueue` (conductor#203), the
  session of one Card that started after a stop, for ObanUniqueJob (`started_again/1`, conductor#741), and the
  requests to run a Check again that the stored jobs of one Card name (`requests/1`, conductor#545) and the notices of one Card (`notices/1`, conductor#696), for the StateKeeper's
  helper `StateKeeper.CardTable`.

  It deletes through Oban (`Oban.delete_all_jobs/2`), and reads the jobs through `Oban.Repo`.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.ObanUniqueJob
  alias Oban.Repo

  # The states of a job that has still to run.
  @waiting ["available", "scheduled", "retryable", "executing"]

  @doc """
  Deletes each job of `card` that ran: completed, cancelled or discarded. A job that waits, retries or runs stays: it
  has still to run. Gives `:waiting` when such a job stays, and `:none` when the Card has no job left.

  It reads the jobs that wait before it deletes. So a job that ends between the read and the delete goes too, and
  `:none` means that the Card has no job.
  """
  @spec delete_ran(String.t()) :: :waiting | :none
  def delete_ran(card) do
    waiting? =
      Repo.exists?(
        Oban.config(),
        of_card(card, @waiting)
      )

    {:ok, _count} = Oban.delete_all_jobs(of_card(card, ["completed", "cancelled", "discarded"]))
    if waiting?, do: :waiting, else: :none
  end

  @doc """
  The state of the kept job of the Command `name` for each Card (conductor#203): `:waiting` while the job has still
  to run, and `:ran` once it ran. A kept job is one that drops a repeat: Oban's unique states. A Card with no kept job
  of the Command is not in the map: none ran, or its job failed 3 times or was cancelled, so a new job of it is not
  dropped. The StateKeeper reads the starts of the Engineers at each `Engineers` Fact, to find the Cards in Build that
  wait for an Engineer.
  """
  @spec kept(atom()) :: %{String.t() => :waiting | :ran}
  def kept(name) do
    from(job in Oban.Job,
      where: job.worker == ^inspect(ObanUniqueJob),
      where: job.state in ^(@waiting ++ ["completed"]),
      where: fragment("json_extract(?, '$.command')", job.args) == ^Atom.to_string(name),
      select: {fragment("json_extract(?, '$.card')", job.args), job.state}
    )
    |> then(&Repo.all(Oban.config(), &1))
    |> Enum.reduce(%{}, fn {card, state}, kept ->
      Map.update(kept, card, kind(state), &max(&1, kind(state)))
    end)
  end

  @doc """
  Each kept start and restart of an Engineer by Card, the oldest first (conductor#654): the id of its job, its
  Command, `:waiting` or `:ran` as `kept/1` gives them, the time Conductor queued it, and the time it ran (nil while it
  waits). The StateKeeper reads them at each pass: each start of a Card names the session that it follows, and the
  times bound an Engineer that keeps dying (`Conductor.Core.Events.BuildQueue`).
  """
  @spec starts() :: %{String.t() => [Conductor.Core.Events.BuildQueue.start()]}
  def starts do
    from(job in Oban.Job,
      where: job.worker == ^inspect(ObanUniqueJob),
      where: job.state in ^(@waiting ++ ["completed"]),
      where:
        fragment("json_extract(?, '$.command')", job.args) in [
          "start_engineer",
          "restart_engineer"
        ],
      order_by: [asc: job.id],
      select:
        {fragment("json_extract(?, '$.card')", job.args),
         fragment("json_extract(?, '$.command')", job.args), job.id, job.state, job.inserted_at,
         job.completed_at}
    )
    |> then(&Repo.all(Oban.config(), &1))
    |> Enum.group_by(
      fn {card, _command, _id, _state, _queued, _ran} -> card end,
      fn {_card, command, id, state, queued, ran} ->
        %{id: id, command: command, state: kind(state), queued_at: queued, ran_at: ran}
      end
    )
  end

  @doc """
  The session of `card` that started after a stop of its Engineer ran, by its Card, as `CommandPicker.after_end/2` reads
  it (conductor#741): the job id of its newest start as text. An empty map when no stop ran before that start: then the
  first stop still holds for the session. A `label_only` run is no stop, as it ends no session.
  """
  @spec started_again(String.t()) :: %{String.t() => String.t()}
  def started_again(card) do
    ran = for %{state: :ran} = start <- starts()[card] || [], do: start

    case Enum.max_by(ran, & &1.id, fn -> nil end) do
      %{id: id, ran_at: at} -> if stopped_before?(card, at), do: %{card => "#{id}"}, else: %{}
      nil -> %{}
    end
  end

  # True when a stop of the Card's Engineer ran before `at`.
  defp stopped_before?(card, at),
    do:
      Repo.exists?(
        Oban.config(),
        from(job in of_card(card, ["completed"]),
          where: fragment("json_extract(?, '$.command')", job.args) == "stop_engineer",
          where: is_nil(fragment("json_extract(?, '$.label_only')", job.args)),
          where: job.completed_at < ^at
        )
      )

  @doc """
  The newest request to run a Check again of each Check that the stored jobs of `card` name (conductor#545): the name
  of the Check and the time of the request, from the args `check` and `again` of the request's fix job
  (`Conductor.Core.Events.CheckRanAgain`). A job in any state counts: the job queue keeps the request until the Card is
  Done or the Pruner deletes the job.
  """
  @spec requests(String.t()) :: %{String.t() => String.t()}
  def requests(card) do
    from(job in all_of_card(card),
      where: not is_nil(fragment("json_extract(?, '$.check')", job.args)),
      where: not is_nil(fragment("json_extract(?, '$.again')", job.args)),
      # The newest job wins: Map.new keeps the last value of each key.
      order_by: [asc: job.id],
      select:
        {fragment("json_extract(?, '$.check')", job.args),
         fragment("json_extract(?, '$.again')", job.args)}
    )
    |> then(&Repo.all(Oban.config(), &1))
    |> Map.new()
  end

  @doc """
  Each kept `notify_engineer` job of `card`, the oldest first (conductor#696): its fingerprint, `:waiting` or `:ran`,
  and the time of its last run by the Clock (nil for none). A job that Oban discarded typed nothing, so it counts as
  waiting until a later start of the Engineer ran: the new session read the Card. A cancelled job does not count: the
  Owner took its Card off the Board.
  """
  @spec notices(String.t()) :: [
          %{fingerprint: String.t(), state: :waiting | :ran, at: integer() | nil}
        ]
  def notices(card) do
    from(job in of_card(card, @waiting ++ ["completed", "discarded"]),
      where: fragment("json_extract(?, '$.command')", job.args) == "notify_engineer",
      order_by: [asc: job.id],
      select:
        {job.id, job.state,
         %{
           fingerprint: fragment("json_extract(?, '$.fingerprint')", job.args),
           at: fragment("json_extract(?, '$.at')", job.meta)
         }}
    )
    |> then(&Repo.all(Oban.config(), &1))
    |> Enum.map(fn {id, state, notice} -> Map.put(notice, :state, told(state, id, card)) end)
  end

  # The state of the notice of job `id`: `:waiting` for a discarded one that no later start of the Engineer replaced.
  defp told("discarded", id, card) do
    started? = Enum.any?(starts()[card] || [], &(&1.state == :ran and &1.id > id))
    if started?, do: :ran, else: :waiting
  end

  defp told(state, _id, _card), do: kind(state)

  # `:waiting` sorts after `:ran`, so a Card with a job that waits counts as waiting.
  defp kind(state) when state in @waiting, do: :waiting
  defp kind(_ran), do: :ran

  # The jobs of `card` in one of `states`.
  defp of_card(card, states), do: from(job in all_of_card(card), where: job.state in ^states)

  # The jobs of `card` in any state.
  defp all_of_card(card),
    do:
      from(job in Oban.Job,
        where: job.worker == ^inspect(ObanUniqueJob),
        where: fragment("json_extract(?, '$.card')", job.args) == ^card
      )
end
