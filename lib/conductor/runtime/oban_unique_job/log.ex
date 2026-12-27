defmodule Conductor.Runtime.ObanUniqueJob.Log do
  @moduledoc """
  The helper of ObanUniqueJob that writes each run of a Command into the Action log of its Card, through the
  StateKeeper (conductor#59). One run gives one entry: the Card, the Command, its Reason from the job's args, and its
  result: `done`, `failed: <why>` for each failed try, or `stopped: <why>` for a Command that stops. A Command that
  waits (`{:snooze, seconds}`) writes nothing until it runs. A Command that is done but did another job than its own
  (`{:ok, what}`) gives `done: <what>`. The entry also names the job's fingerprint and args, which the table does not
  keep: from the fingerprint the StateKeeper learns which to-do list `tell_tech_lead` typed (conductor#275), and from
  the args what a Command that is done changed on its Card, such as the column of a move (conductor#491).

  It also keeps the result text in the job's `meta`, as `result` (conductor#545): Oban completes a job both for `done`
  and for `done: <what>`, so the job queue holds the text that tells them apart. It keeps the time of the run there
  too, as `at`: the time of the last `Clock` Fact in Unix seconds, as the Action log writes it. Oban stamps its own
  times with the system clock, and Conductor reads each time from the Clock (conductor#126). The Stops read each done
  Command from the job queue through `Conductor.Core.CommandResults.done?/1`, after a restart too.

  A failed write never fails the Command: a StateKeeper that cannot write, or that does not answer, and a failed write
  of the result text, each give one error line in the log, and the Command's result stays as it is.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.StateKeeper

  require Logger

  # The Reason of a job that an older release kept, before jobs carried their Reason.
  @no_reason "No reason: the job is older than conductor#59."

  # The longest reason in a result, in characters. A Card with no required section at all breaks each section rule, and
  # those rules together have under 300 characters (conductor#433).
  @longest 400

  @doc """
  Writes the run of `job` into the Action log and its result text into the job, and gives back `result`, the result of
  its Command.
  """
  @spec write(Oban.Job.t(), result) :: result when result: term()
  def write(_job, {:snooze, _seconds} = result), do: result

  def write(%Oban.Job{args: args} = job, result) do
    keep(job, outcome(result), clock())
    log(args, result)
  end

  # The time of the last Clock Fact in Unix seconds, or nil before the first one or while the StateKeeper does not
  # answer: the run then has no time for the Stops (`StateKeeper.StopTable.done/0`).
  defp clock do
    StateKeeper.now()
  rescue
    RuntimeError -> nil
  catch
    :exit, _reason -> nil
  end

  # Keeps `text` as the result of `job` in its `meta`, with the time `at`. Oban completes the job after the run, and
  # keeps `meta`. A job that Oban runs with no row, as `Oban.Testing.perform_job/3` does, has no id and keeps nothing.
  defp keep(%Oban.Job{id: nil}, _text, _at), do: :ok

  defp keep(%Oban.Job{id: id, args: args}, text, at) do
    Oban.Repo.update_all(
      Oban.config(),
      from(job in Oban.Job,
        where: job.id == ^id,
        update: [
          set: [meta: fragment("json_set(?, '$.result', ?, '$.at', ?)", job.meta, ^text, ^at)]
        ]
      ),
      []
    )
  rescue
    error ->
      Logger.error(
        "ObanUniqueJob could not keep the result of #{args["command"]} of #{args["card"]}: " <>
          Exception.message(error)
      )
  end

  defp log(args, result) do
    with :error <-
           StateKeeper.log_action(%{
             card: args["card"],
             command: args["command"],
             reason: args["reason"] || @no_reason,
             result: outcome(result),
             fingerprint: args["fingerprint"],
             args: args
           }),
         do: Logger.error("ObanUniqueJob could not log #{args["command"]} of #{args["card"]}")

    result
  catch
    :exit, reason ->
      Logger.error(
        "ObanUniqueJob could not log #{args["command"]} of #{args["card"]}: #{inspect(reason)}"
      )

      result
  end

  defp outcome(:ok), do: "done"
  defp outcome({:ok, what}), do: "done: " <> short(what)
  defp outcome({:error, reason}), do: "failed: " <> short(reason)
  defp outcome({:cancel, reason}), do: "stopped: " <> short(reason)
  defp outcome(other), do: short(other)

  defp short(reason) when is_binary(reason), do: String.slice(reason, 0, @longest)
  defp short(reason), do: reason |> inspect() |> String.slice(0, @longest)
end
