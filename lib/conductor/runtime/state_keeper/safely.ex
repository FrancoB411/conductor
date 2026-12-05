defmodule Conductor.Runtime.StateKeeper.Safely do
  @moduledoc """
  Runs one read or write of a table of the StateKeeper so that it never raises (conductor#53, conductor#210). A failed
  job, such as a write to a busy SQLite, gives `:error` and one error line in the log, so the StateKeeper and the
  Poller pass go on, and the next `Clock` Fact tries again. The helpers of the StateKeeper's tables call it.
  """

  require Logger

  @doc "`{:ok, result}` of `job`, or `:error` and a log line that names `what` when `job` raises."
  @spec run(String.t(), (-> result)) :: {:ok, result} | :error when result: term()
  def run(what, job) do
    {:ok, job.()}
  rescue
    error ->
      Logger.error("The StateKeeper could not #{what}: #{Exception.message(error)}")
      :error
  end
end
