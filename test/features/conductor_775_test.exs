defmodule Conductor.Features.Conductor775Test do
  # dendral/conductor#775: CI runs only jobs that check something, and Conductor reads the result of each one by its own
  # name. Master of the Gitea twin (test/support/adapters/git_host/gitea/twin.ex) holds the real CI files of this repo,
  # so the required checks of each scenario are the real jobs. The test
  # test/architecture/each_ci_job_checks_something_test.exs keeps the rules of the CI files.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-775.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Workflows
  alias Conductor.BoardActions
  alias Conductor.Core.CILog
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @head "c0ffee1"
  @laws "PR QA / laws (pull_request)"
  @suite "PR QA / suite (pull_request)"

  # The jobs that repeated the result of others, and the no-op.
  @gone [
    "PR QA / test (pull_request)",
    "PR QA / e2e (pull_request)",
    "PR current / pr-current (pull_request)"
  ]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: The last real job ends

  defgiven ~r/^a pull request whose real CI jobs all passed\z/, _, _ do
    card = card_with_pull(ci_files())
    [last | others] = real_jobs()
    for job <- others, do: Twin.job_status(card, job, "success")
    Twin.job_status(card, last, "pending")
    tick(card)
    assert StateKeeperReads.results(card)[CIEnded].result == :wait
    {:ok, %{card: card, last: last}}
  end

  defwhen ~r/^the last of them ends\z/, _, %{card: card, last: last} do
    Twin.job_status(card, last, "success")
    tick(card)
    :ok
  end

  defthen ~r/^Conductor sees CI as green with no other job\z/, _, %{card: card} do
    results = StateKeeperReads.results(card)

    for check <- [RequiredChecksReported, CIEnded, CIGreen],
        do: assert(results[check].result == :pass)

    checks = StateKeeperReads.facts(card).required_checks
    assert Enum.sort(checks.required) == real_jobs()
    assert Enum.sort(checks.reported) == real_jobs()
    for job <- @gone, do: refute(job in checks.required)
  end

  # Scenario: One real job fails

  defgiven ~r/^a pull request where only the job "laws" failed\z/, _, _ do
    card = card_with_pull(ci_files())
    Twin.failed_job(card, 2, @laws, "1) test a law\n1 test, 1 failure\n")
    {:ok, %{card: card}}
  end

  defwhen ~r/^its CI ends\z/, _, %{card: card} do
    for job <- real_jobs() -- [@laws], do: Twin.job_status(card, job, "success")
    tick(card)
    :ok
  end

  defthen ~r/^Conductor sees CI as red\z/, _, %{card: card} do
    results = StateKeeperReads.results(card)
    assert results[CIEnded].result == :pass
    assert results[CIGreen].result == :fail
  end

  # Conductor tells the Engineer to call the tool ci_log, whose answer names each failed job.
  defthen ~r/^the Engineer reads the name "laws"\z/, _, %{card: card} do
    assert FakeAISession.prompts() == [{card, @head}]
    assert {:ok, logs} = Gitea.failed_job_logs(card, @head)
    assert [%{name: @laws}] = CILog.answer(card, @head, "failure", logs).jobs
  end

  # Scenario: A job never starts

  defgiven ~r/^a pull request whose job "suite" gave no status\z/, _, _ do
    {:ok, %{card: card_with_pull(ci_files())}}
  end

  defwhen ~r/^every other job passed\z/, _, %{card: card} do
    for job <- real_jobs() -- [@suite], do: Twin.job_status(card, job, "success")
    tick(card)
    :ok
  end

  defthen ~r/^Conductor still waits for "suite"\z/, _, %{card: card} do
    assert StateKeeperReads.results(card)[RequiredChecksReported].result == :wait
    checks = StateKeeperReads.facts(card).required_checks
    assert checks.required -- checks.reported == [@suite]
    assert Twin.column(card) == "Build"
  end

  # The old job test caught each of these; now Conductor reads them from the real job.
  test "CI is not green when any one real job failed, was cancelled or never started" do
    for job <- real_jobs(), result <- [:failed, :cancelled, :never_started] do
      card = card_with_pull(ci_files())
      for other <- real_jobs() -- [job], do: Twin.job_status(card, other, "success")

      case result do
        :failed -> Twin.job_status(card, job, "failure", description: "Failing after 7s")
        :cancelled -> Twin.job_status(card, job, "failure", description: "Canceled after 22s")
        :never_started -> :ok
      end

      {:ok, pull} = Gitea.pull_request(card)
      {:ok, required} = Gitea.required_checks(repo(card), pull.base, ["lib/report.ex"])

      green? = pull.ci == "success" and required -- pull.reported == []
      refute green?, "#{job} #{result}, and CI is green"
    end
  end

  # The pull request that removes a required check: Conductor waits for the check, which master still names. The Owner
  # merges it by hand, and Conductor then moves its Card to Done.
  test "Conductor waits for a job that the pull request removes, and the Owner's merge moves the Card to Done" do
    old = "name: PR current\non: pull_request\njobs:\n  pr-current:\n    runs-on: ubuntu-latest\n"
    card = card_with_pull(Map.put(ci_files(), ".gitea/workflows/pr-current.yml", old))
    for job <- real_jobs(), do: Twin.job_status(card, job, "success")
    tick(card)

    assert StateKeeperReads.results(card)[RequiredChecksReported].result == :wait
    assert %{merged: false} = Twin.pull_request(card)

    Twin.owner_merges(card)
    for _tick <- 1..3, do: tick(card)
    assert Twin.column(card) == "Done"
    assert StateKeeperReads.stage(card) == :done
  end

  test "no file outside docs/ holds the shortcut tag of the job pr-current" do
    # The tag in two parts, so this file does not hold it.
    tag = "sc-" <> "51266c90"
    {files, code} = System.cmd("git", ["grep", "--files-with-matches", tag, "--", ".", ":!docs/"])
    assert {files, code} == {"", 1}
  end

  # The status name of each job of the real CI files that runs on a pull request.
  defp real_jobs do
    for({path, text} <- ci_files(), name <- Workflows.required(path, text, :unknown), do: name)
    |> Enum.sort()
  end

  defp ci_files, do: Map.new(Path.wildcard(".gitea/workflows/*.yml"), &{&1, File.read!(&1)})

  # A Card in Build of a repo of its own whose Engineer waits between turns, with a pull request at @head. Master holds
  # the CI files `files`.
  defp card_with_pull(files) do
    card = Twin.add_card("jobs-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    HookPass.send(card, "Stop", DateTime.truncate(DateTime.utc_now(), :second), %{})

    Twin.open_pull_request(card, @head, ["lib/report.ex"])
    [%{merge_base: base}] = Twin.pulls(repo(card))
    Twin.commit_tree(repo(card), base, files)
    card
  end

  defp repo(card), do: card |> String.split("#") |> hd()

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end
