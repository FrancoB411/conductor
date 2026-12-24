defmodule Conductor.Inputs.Sensors.GitHost.FailedJobReaderTest do
  @moduledoc """
  The FailedJobReader reads the log of each failed CI job on its own (dendral/conductor#737): an error of one log
  hides no other job, and a pass with no new red job makes no call for a log. The tests drive the real Gitea Adapter
  through the Gitea twin.
  """

  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Runtime.StateKeeper

  @test_job "PR QA / test (pull_request)"
  @laws_job "PR QA / laws (pull_request)"
  @step "OWNER STEP: make review-writes PR=954"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(Conductor.FakeAISession)

    card = Twin.add_card("reader-#{System.unique_integer([:positive])}")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "failure")
    {:ok, card: card}
  end

  test "an error of Gitea for one of two logs leaves both jobs in the Fact, one with no log", %{
    card: card
  } do
    Twin.failed_job(card, 2, @laws_job, @step)

    # Gitea lists the jobs of the run and gives no log, or lists no jobs: the job has no log.
    for route <- [:job_logs, :run_jobs] do
      Twin.push(card, "head-#{route}", "")
      Twin.ci(card, "failure")
      Twin.failed_job(card, 2, @laws_job, @step)
      Twin.fail(card, route, 500)

      log = capture_log(fn -> :ok = GitHost.read(card) end)

      assert [
               %{name: @test_job, log: :missing, owner_step: nil},
               %{name: @laws_job, log: :read, owner_step: @step}
             ] = jobs(card)

      # A job with no log may be a failed test, so the Engineer gets it.
      assert StateKeeper.pull_request(card).owner_step == nil
      assert log =~ "gave no log of the failed CI job #{@test_job} of #{card}"
    end
  end

  test "a pass with the same red jobs makes no call for a log, and a new red job gives one", %{
    card: card
  } do
    for _pass <- 1..3, do: :ok = GitHost.read(card)
    assert Twin.log_reads(card) == 1

    Twin.failed_job(card, 2, @laws_job, "1 test, 1 failure\n")
    for _pass <- 1..3, do: :ok = GitHost.read(card)
    assert Twin.log_reads(card) == 2
    assert [%{name: @test_job}, %{name: @laws_job}] = jobs(card)

    # A new run of the check on the same commit has its own log.
    Twin.failed_job(card, 3, @laws_job, @step)
    :ok = GitHost.read(card)
    assert Twin.log_reads(card) == 3
    assert [%{name: @test_job}, %{name: @laws_job, owner_step: @step}] = jobs(card)
  end

  test "a missing log is read again at most once in a minute", %{card: card} do
    now = Clock.now()
    Twin.fail_times(card, :job_logs, 3, 404)

    capture_log(fn ->
      at(now, card)
      at(now + 59, card)
      assert Twin.fault(card, :job_logs) == {:times, 2, 404}

      at(now + 60, card)
      at(now + 119, card)
      assert Twin.fault(card, :job_logs) == {:times, 1, 404}
      assert [%{log: :missing}] = jobs(card)
    end)
  end

  # One read of the Card at the time `now` of the Clock.
  defp at(now, card) do
    Mimic.stub(Clock, :now, fn -> now end)
    :ok = GitHost.read(card)
  end

  defp jobs(card), do: StateKeeper.pull_request(card).failed_jobs
end
