defmodule Conductor.Runtime.CommandJobs do
  @moduledoc """
  The tests' read of the Oban jobs of one Command of a Card (conductor#495, conductor#588). It lives in the boundary of
  Runtime, as it reads the tables of the Repo.
  """

  alias Conductor.Runtime.Storage.Repo

  @doc "The Oban jobs of the Command `command` for `card`, oldest first."
  @spec of(String.t(), String.t()) :: [Oban.Job.t()]
  def of(card, command) do
    Oban.Job
    |> Repo.all()
    |> Enum.filter(&(&1.args["card"] == card and &1.args["command"] == command))
    |> Enum.sort_by(& &1.id)
  end
end
