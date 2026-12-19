defmodule Conductor.Runtime.Storage.FullRuns do
  @moduledoc """
  The tables of the StateKeeper at full size (conductor#603): the Action log and the Stops of 1,000 ended Card runs
  (guides/architecture/capacity.md), about 30 entries of the Action log and 10 Stops for each run, for the tests of the
  load work of each page. It lives in the boundary of Runtime, as it writes the tables of the Repo.
  """

  alias Conductor.Runtime.Storage.Action
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @runs 1_000

  @doc "Inserts the Action log and the Stops of 1,000 Card runs that ended before `t0`."
  @spec insert(DateTime.t()) :: :ok
  def insert(t0) do
    for chunk <- Enum.chunk_every(actions(t0), 5_000), do: Repo.insert_all(Action, chunk)
    for chunk <- Enum.chunk_every(stops(t0), 5_000), do: Repo.insert_all(Stop, chunk)
    :ok
  end

  # About 30 entries of the Action log for each run.
  defp actions(t0),
    do:
      for(
        run <- 1..@runs,
        n <- 1..30,
        do: %{
          card: "conductor##{run}",
          command: "start_engineer",
          reason: "a run",
          result: "ok",
          at: DateTime.add(t0, -(run * 30 + n) * 60)
        }
      )

  # About 10 ended Stops for each run.
  defp stops(t0) do
    for run <- 1..@runs, n <- 1..10 do
      began = DateTime.add(t0, -(run * 10 + n) * 600)

      %{
        card: "conductor##{run}",
        cause: "ci-running",
        text: "Pushed. CI runs.",
        began_at: began,
        ended_at: DateTime.add(began, 300),
        ended_by: "ci-ended"
      }
    end
  end
end
