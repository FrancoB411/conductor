defmodule Conductor.Runtime.ObanUniqueJob.Log do
  @moduledoc """
  The helper of ObanUniqueJob that writes each run of a Command into the Action log of its Card, through the
  StateKeeper (conductor#59). One run gives one entry: the Card, the Command, its Reason from the job's args, and its
  result: `done`, `failed: <why>` for each failed try, or `stopped: <why>` for a Command that stops. A Command that
  waits (`{:snooze, seconds}`) writes nothing until it runs. A Command that is done but did another job than its own
  (`{:ok, what}`) gives `done: <what>`. The entry also names the job's fingerprint and args, which the table does not
  keep: from the fingerprint the StateKeeper learns which to-do list `tell_tech_lead` typed (conductor#275), and from
  the args what a Command that is done changed on its Card, such as the column of a move (conductor#491).

  A failed write never fails the Command: a StateKeeper that cannot write, or that does not answer, gives one error line
  in the log, and the Command's result stays as it is.
  """

  alias Conductor.Runtime.StateKeeper

  require Logger

  # The Reason of a job that an older release kept, before jobs carried their Reason.
  @no_reason "No reason: the job is older than conductor#59."

  @doc "Writes the run of the job with `args` into the Action log, and gives back `result`, the result of its Command."
  @spec write(map(), result) :: result when result: term()
  def write(_args, {:snooze, _seconds} = result), do: result

  def write(args, result) do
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

  defp short(reason) when is_binary(reason), do: String.slice(reason, 0, 120)
  defp short(reason), do: reason |> inspect() |> String.slice(0, 120)
end
