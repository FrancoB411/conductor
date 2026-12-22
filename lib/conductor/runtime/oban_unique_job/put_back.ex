defmodule Conductor.Runtime.ObanUniqueJob.PutBack do
  @moduledoc """
  Puts back each job that is `executing` when a copy starts its work (conductor#696). The application starts it right
  before Oban, so it runs after the copy took the lock and before the queue starts. Only the holder of the lock runs
  jobs, so each such job lost its process: a hand-over of Deploy or a crash stopped it. Oban then runs it at once, with
  no wait for Lifeline.

  A job keeps the count of its tries, but a job that a stop took in its last try gets that try again: Oban runs no job
  that has no try left, and a stop is no failure of the Command.

  It starts no process. A failed update gives one error line in the log and never stops the start: Lifeline puts the
  jobs back later.

  **Bound:** one database update at each start of the work.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Repo

  @doc "The child spec of the one update, for the work of a copy."
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_arg),
    do: %{id: __MODULE__, start: {__MODULE__, :start_link, [nil]}, restart: :transient}

  @doc "Puts back each `executing` job, and starts no process."
  @spec start_link(term()) :: :ignore
  def start_link(_arg) do
    _done_or_logged =
      Safely.run("put back the jobs that lost their process", fn ->
        Repo.update_all(
          from(job in Oban.Job,
            where: job.state == "executing",
            update: [
              set: [
                state: "available",
                attempt: fragment("min(?, ? - 1)", job.attempt, job.max_attempts)
              ]
            ]
          ),
          []
        )
      end)

    :ignore
  end
end
