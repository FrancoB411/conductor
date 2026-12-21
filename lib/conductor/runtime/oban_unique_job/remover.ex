defmodule Conductor.Runtime.ObanUniqueJob.Remover do
  @moduledoc """
  Deletes the jobs of a Done Card from Oban's jobs table, which `Conductor.Runtime.ObanUniqueJob` owns
  (guides/architecture/capacity.md, rule 3). Only the StateKeeper's helper `StateKeeper.CardTable` calls `delete_ran/1`
  (conductor#196; docs/decisions/20261205042153-done-card-jobs-go.md).

  It also reads which Cards have a kept job of one Command (`kept/1`), for the StateKeeper's helper
  `StateKeeper.EngineerQueue` (conductor#203), and the requests to run a Check again that the stored jobs of one Card
  name (`requests/1`, conductor#545), for the StateKeeper's helper `StateKeeper.CardTable`.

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
