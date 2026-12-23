defmodule Conductor.Features.Conductor737Test do
  # dendral/conductor#737: Conductor reads each Card of the Board and each failed job of a commit on its own. A CI log
  # that Gitea cannot give stops no read of another Card, and a job with an Owner step hides no test that fails later.
  # The steps drive the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), and
  # the test Engineer (test/support/fake_ai_session.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-737.feature"

  import ExUnit.CaptureLog

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @job "PR QA / test (pull_request)"
  @step "OWNER STEP: make review-writes PR=954"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: Gitea cannot give the log of a failed job

  # Card A stands between two other Cards, so the read of the Board reaches one Card before it and one after it. The
  # commits are new since the last read of the Board.
  defgiven ~r/^Card A has a red CI, and Gitea answers 404 for the log of its failed job\z/,
           _,
           _ do
    [before, card, later] = for name <- ~w(before a later), do: card_in_build(name)
    for other <- [before, later], do: Twin.open_pull_request(other, "c0ffee9", ["lib/report.ex"])
    red(card)
    Twin.fail_times(card, :job_logs, 10, 404)
    {:ok, %{card: card, others: [before, later]}}
  end

  defwhen ~r/^the Board Sensor reads the Board\z/, _, _ do
    {:ok, %{log: capture_log(fn -> pass() end)}}
  end

  defthen ~r/^the StateKeeper gets the Facts of every other Card\z/, _, %{others: others} do
    for other <- others,
        do: assert(%{pull_request: %{head: "c0ffee9"}} = StateKeeperReads.facts(other))

    :ok
  end

  defthen ~r/^Card A waits on its Engineer with the Cause ci-failed\z/,
          _,
          %{card: card} = state do
    assert FakeAISession.prompts() == [{card, "c0ffee1"}]
    assert %{cause: "ci-failed"} = open_stop(card)

    # One warning names the Card and the job.
    assert [_before, warning] = String.split(state.log, "gave no log of the failed CI job")
    assert warning =~ @job
    assert warning =~ card
    :ok
  end

  # Scenario: The log comes later

  defgiven ~r/^Gitea gave no log for a failed job in the last pass\z/, _, _ do
    card = card_in_build("a")
    red(card)
    Twin.job_log(card, @step)
    Twin.fail(card, :job_logs, 404)
    capture_log(fn -> pass() end)

    assert [%{name: @job, log: :missing, owner_step: nil}] = failed_jobs(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Gitea gives the log in a later pass\z/, _, _ do
    later = Clock.now() + 60
    Mimic.stub(Clock, :now, fn -> later end)
    pass()
    :ok
  end

  defthen ~r/^the Fact of Card A holds the log\z/, _, %{card: card} do
    assert [%{name: @job, log: :read, owner_step: @step}] = failed_jobs(card)
    assert %{cause: "owner-decision", text: @step} = open_stop(card)
    :ok
  end

  # Scenario: A test fails after the job with the Owner step

  defgiven ~r/^a job of the newest commit failed with an "OWNER STEP:" line\z/, _, _ do
    card = card_in_build("a")
    Twin.job_log(card, @step)
    red(card)
    pass()

    assert %{cause: "owner-decision"} = open_stop(card)
    assert FakeAISession.prompts() == []
    {:ok, %{card: card}}
  end

  defwhen ~r/^a test job of the same commit fails later\z/, _, %{card: card} do
    Twin.failed_job(card, 2, "PR QA / laws (pull_request)", "1 test, 1 failure\n")
    pass()
    :ok
  end

  defthen ~r/^Conductor tells the Engineer of the failed test\z/, _, %{card: card} do
    assert FakeAISession.prompts() == [{card, "c0ffee1"}]
    assert %{cause: "ci-failed"} = open_stop(card)
    :ok
  end

  # A Card in Build whose Engineer runs and waits between turns (conductor#274).
  defp card_in_build(name) do
    card = Twin.add_card("#{name}-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    pass()
    HookPass.send(card, "Stop", DateTime.truncate(DateTime.utc_now(), :second), %{})
    card
  end

  defp red(card) do
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "failure")
  end

  defp failed_jobs(card), do: StateKeeper.pull_request(card).failed_jobs

  defp open_stop(card) do
    {:ok, stops} = StateKeeper.stops_of(card)
    Enum.find(stops, &is_nil(&1.ended_at))
  end

  # One pass of the Board Sensor. ObanUniqueJob then runs each Command picked, the Sensor reads what they changed, and
  # the Clock gives each Card its Stop.
  defp pass do
    :ok = Board.read_all()
    Oban.drain_queue(queue: :default)
    :ok = Board.read_all()
    StopsPass.run(DateTime.truncate(DateTime.utc_now(), :second))
  end
end
