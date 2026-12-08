defmodule Conductor.Inputs.Sensors.CILog do
  @moduledoc """
  Reads why CI failed on a Card's pull request, for the Query `ci_log` of the API (conductor#341): the pull request
  and the log of each failed job of its newest commit, through the GitHost Adapter, with Conductor's own Git host token.
  `Conductor.Core.CILog` keeps the lines of each log that explain the failure, and bounds the answer.

  It keeps the rules of each Sensor (guides/architecture/loop-and-state.md, section 3):

  - Each read runs in its own process under this Sensor's `Task.Supervisor`, which the app starts. A read that runs
    past its time limit stops, and a read that crashes stops only itself. Both give the caller an error answer, and the
    API process that asked keeps running.
  - At the end of each read, it sends one `SensorRead` Fact of the Sensor `:ci_log` to the StateKeeper
    (`Conductor.Inputs.SensorReads.send_read/2`): `:ok`, `:timeout` for a read past its time limit, or `:error` for a
    read that crashed or that the GitHost answered with an error. The StateKeeper counts the failed reads in a row,
    and the Owner's to-do list names the CILog Sensor as unreachable after two. Its next read that ends clears it.

  The API answers the caller with the result of the read. The Sensor changes nothing in the OutsideWorld.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CILog
  alias Conductor.Inputs.SensorReads

  require Logger

  @doc "The `Task.Supervisor` of the reads, which the app starts."
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_arg), do: Task.Supervisor.child_spec(name: __MODULE__)

  @doc """
  The answer of `Conductor.Core.CILog` for `card`; `{:error, reason}` when the GitHost cannot read the pull request or
  a log, when the read crashes (`:crash`), or when it runs past the `timeout` of its config, in milliseconds
  (`:timeout`). Only red CI has logs to read.
  """
  @spec read(String.t()) :: {:ok, CILog.answer()} | {:error, term()}
  def read(card) do
    task = Task.Supervisor.async_nolink(__MODULE__, fn -> read_now(card) end)
    limit = Application.fetch_env!(:conductor, __MODULE__)[:timeout]

    answer =
      case Task.yield(task, limit) || Task.shutdown(task, :brutal_kill) do
        {:ok, answer} -> answer
        {:exit, reason} -> crashed(card, reason)
        nil -> {:error, :timeout}
      end

    :ok = SensorReads.send_read(:ci_log, result(answer))
    answer
  end

  defp result({:ok, _answer}), do: :ok
  defp result({:error, :timeout}), do: :timeout
  defp result({:error, _reason}), do: :error

  # The reason of a crash stays in Conductor's log: its stack can hold the request, with the token header.
  defp crashed(card, reason) do
    Logger.warning("The read of the CI log of #{card} crashed: #{Exception.format_exit(reason)}")
    {:error, :crash}
  end

  defp read_now(card) do
    with {:ok, pull} <- GitHost.pull_request(card),
         {:ok, logs} <- logs(card, pull),
         do: {:ok, CILog.answer(card, pull && pull.head, pull && pull.ci, logs)}
  end

  defp logs(card, %{head: head, ci: ci}) when is_binary(head) and ci in ~w(failure error),
    do: GitHost.failed_job_logs(card, head)

  defp logs(_card, _pull), do: {:ok, []}
end
