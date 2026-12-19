defmodule Conductor.Runtime.StartJobs do
  @moduledoc """
  The tests' write of the time of each start of an Engineer in Oban's jobs table (conductor#533). Oban stamps a job with
  the wall clock, and a feature test's Clock Facts run at a fixed time. The start budget runs from that stamp
  (`StateKeeper.StopTable.newest_done/0`), so a test sets it to the time of its scenario. No code of lib/ writes the
  stamp, so this file lives here, not in lib/ (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.Storage.Repo

  @doc "The time that Oban stamped on each `start_engineer` job of `card` becomes `at`. Raises when it has none."
  @spec queued_at(String.t(), DateTime.t()) :: :ok
  def queued_at(card, at) do
    {count, _rows} =
      Repo.update_all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == "start_engineer"
        ),
        set: [inserted_at: at]
      )

    if count > 0, do: :ok, else: raise("no start_engineer job of #{card}")
  end
end
