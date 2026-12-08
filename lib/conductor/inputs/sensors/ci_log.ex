defmodule Conductor.Inputs.Sensors.CILog do
  @moduledoc """
  Reads why CI failed on a Card's pull request, for the Query `ci_log` of the API (conductor#341): the pull request
  and the log of each failed job of its newest commit, through the GitHost Adapter, with Conductor's own Git host token.
  `Conductor.Core.CILog` keeps the lines of each log that explain the failure, and bounds the answer.

  It reads and changes nothing else, and sends no Fact: the API answers the caller with the result.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CILog

  @doc """
  The answer of `Conductor.Core.CILog` for `card`; `{:error, reason}` when the GitHost cannot read the pull request or
  a log. Only red CI has logs to read.
  """
  @spec read(String.t()) :: {:ok, CILog.answer()} | {:error, term()}
  def read(card) do
    with {:ok, pull} <- GitHost.pull_request(card),
         {:ok, logs} <- logs(card, pull),
         do: {:ok, CILog.answer(card, pull && pull.head, pull && pull.ci, logs)}
  end

  defp logs(card, %{head: head, ci: ci}) when is_binary(head) and ci in ~w(failure error),
    do: GitHost.failed_job_logs(card, head)

  defp logs(_card, _pull), do: {:ok, []}
end
