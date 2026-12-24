defmodule Conductor.Inputs.Sensors.GitHost.FailedJobReader do
  @moduledoc """
  Reads the failed CI jobs of the red newest commit of a Card's pull request for the `PullRequest` Fact, each with the
  Owner step that its log names (`failed_jobs`, conductor#674). It reads the log of each failed job once: a later read of
  the same red commit takes the job from the StateKeeper's `PullRequest` Fact, and reads only the log of a job that
  failed since. A log that the Git host cannot give fails no read: the Fact holds the job with no log, and this reader
  asks for the log again after a minute (conductor#737). It reads through the GitHost Adapter and changes nothing.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Runtime.StateKeeper

  require Logger

  # The seconds between two reads of a log that the Git host could not give (conductor#737).
  @log_again 60

  @doc "The failed jobs of `pull_request`, the pull request of `card` or nil; nil while CI passes or runs."
  @spec read(String.t(), GitHost.pull_request() | nil) :: [PullRequest.failed_job()] | nil
  def read(card, %{head: head, ci: ci} = pull_request)
      when is_binary(head) and ci in ~w(failure error) do
    known = known(StateKeeper.pull_request(card), head)
    for job <- pull_request[:red_jobs] || [], do: failed_job(card, job, known[job.address])
  end

  def read(_card, _pull_request), do: nil

  # The failed jobs that the StateKeeper's Fact holds of the commit `head`, by their address.
  defp known(%PullRequest{head: head, failed_jobs: jobs}, head) when is_list(jobs),
    do: Map.new(jobs, &{&1.address, &1})

  defp known(_other, _head), do: %{}

  # A log that Conductor read stays as it is. A missing log is read again after @log_again seconds. Unlike each other
  # read of the GitHost Sensor, a failed read of a log raises nothing: it would hide each Card that comes after this one
  # (conductor#737).
  defp failed_job(_card, _job, %{log: :read} = known), do: known

  defp failed_job(card, job, known) do
    now = Clock.now()

    if known && now - known.read_at < @log_again,
      do: known,
      else: PullRequest.failed_job(job, log(card, job), now)
  end

  defp log(card, job) do
    case GitHost.job_log(card, job) do
      {:ok, log} ->
        log

      {:error, reason} ->
        Logger.warning(
          "The Git host gave no log of the failed CI job #{job.name} of #{card}: #{inspect(reason)}"
        )

        nil
    end
  end
end
