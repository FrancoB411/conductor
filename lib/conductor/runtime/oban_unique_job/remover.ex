defmodule Conductor.Runtime.ObanUniqueJob.Remover do
  @moduledoc """
  Deletes the jobs of a Done Card from Oban's jobs table, which `Conductor.Runtime.ObanUniqueJob` owns
  (guides/architecture/capacity.md, rule 3). Only the StateKeeper's helper `StateKeeper.CardTable` calls it
  (conductor#196; docs/decisions/20261205042153-done-card-jobs-go.md).

  It deletes through Oban (`Oban.delete_all_jobs/2`), and reads the jobs that wait through `Oban.Repo`.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.ObanUniqueJob

  @doc """
  Deletes each job of `card` that ran: completed, cancelled or discarded. A job that waits, retries or runs stays: it
  has still to run. Gives `:waiting` when such a job stays, and `:none` when the Card has no job left.

  It reads the jobs that wait before it deletes. So a job that ends between the read and the delete goes too, and
  `:none` means that the Card has no job.
  """
  @spec delete_ran(String.t()) :: :waiting | :none
  def delete_ran(card) do
    waiting? =
      Oban.Repo.exists?(
        Oban.config(),
        of_card(card, ["available", "scheduled", "retryable", "executing"])
      )

    {:ok, _count} = Oban.delete_all_jobs(of_card(card, ["completed", "cancelled", "discarded"]))
    if waiting?, do: :waiting, else: :none
  end

  # The jobs of `card` in one of `states`.
  defp of_card(card, states),
    do:
      from(job in Oban.Job,
        where: job.worker == ^inspect(ObanUniqueJob),
        where: job.state in ^states,
        where: fragment("json_extract(?, '$.card')", job.args) == ^card
      )
end
