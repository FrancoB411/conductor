defmodule Conductor.Runtime.CommandJobs do
  @moduledoc """
  The tests' read of the Oban jobs of one Command of a Card (conductor#495, conductor#588), and their cancel
  (conductor#630). It lives in the boundary of Runtime, as it reads the tables of the Repo.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.Storage.Repo

  @doc "The Oban jobs of the Command `command` for `card`, oldest first."
  @spec of(String.t(), String.t()) :: [Oban.Job.t()]
  def of(card, command) do
    Oban.Job
    |> Repo.all()
    |> Enum.filter(&(&1.args["card"] == card and &1.args["command"] == command))
    |> Enum.sort_by(& &1.id)
  end

  @doc """
  Cancels each queued job of the Command `command` for `card`, such as the merge that the walk picked of a green,
  reviewed Card (conductor#630). A cancelled job is not in flight and is no failed Command, so a test of a Card in
  Review whose merge does not run sees the Stops of that Card.
  """
  @spec cancel(String.t(), String.t()) :: :ok
  def cancel(card, command) do
    {:ok, _count} =
      Oban.cancel_all_jobs(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == ^command
        )
      )

    :ok
  end
end
