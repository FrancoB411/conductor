defmodule Conductor.Features.Conductor674Test do
  # dendral/conductor#674: a red CI job whose log has a line that starts with "OWNER STEP:" waits on the Owner. When
  # every failed job of the newest commit names an Owner step, the Card gets an `owner-decision` Stop whose text names
  # the step, and Conductor sends its Engineer no prompt of red CI and no Fresh Start for that commit.
  # The steps drive the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), whose
  # CI is one Gitea Actions job, and the test Engineer (test/support/fake_ai_session.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-674.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.CardText

  @step "OWNER STEP: make review-writes REPO=Dendral-Platform PR=954"

  # The log of the PR rules job: the runner stamps each line with its time, as Gitea writes it.
  @owner_log """
  2026-12-21T07:01:00.0000000Z Checking the PR rules of PR 954
  2026-12-21T07:01:01.0000000Z No PASS marker of make review-writes on PR 954.
  2026-12-21T07:01:01.0000000Z #{@step}
  2026-12-21T07:01:02.0000000Z ##[error]Process completed with exit code 1.
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: The PR rules job waits for the Owner's write review

  defgiven ~r/^a Card in Build whose newest commit fails only one required check\z/, _, _ do
    card = card_in_build()
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    {:ok, %{card: card}}
  end

  defgiven ~r/^the failed job's log has the line "(?<line>[^"]+)"\z/, %{line: line}, %{card: card} do
    assert line == @step
    Twin.job_log(card, @owner_log)
    Twin.ci(card, "failure")
    :ok
  end

  defwhen ~r/^Conductor reads the failed CI\z/, _, %{card: card} do
    ticks(card, 3)
    :ok
  end

  defthen ~r/^the Card gets an owner-decision Stop whose text names the step\z/, _, %{card: card} do
    assert %{cause: "owner-decision", text: text} = open_stop(card)
    assert text =~ @step

    # The GitHost Sensor read the log of the failed job once for the commit, in three reads of the Card.
    assert Twin.log_reads(card) == 1
    :ok
  end

  defthen ~r/^Conductor sends no tell_engineer and no fresh_start for that commit\z/,
          _,
          %{card: card} do
    assert CommandJobs.of(card, "tell_engineer") == []
    assert FakeAISession.prompts() == []

    # A second commit that fails only on the Owner step gives no Fresh Start either, though CI failed on two commits.
    Twin.push(card, "c0ffee2", "")
    Twin.ci(card, "failure")
    ticks(card, 2)

    assert CommandJobs.of(card, "fresh_start") == []
    assert FakeAISession.fresh_starts() == []
    assert FakeAISession.prompts() == []
    assert %{cause: "owner-decision"} = open_stop(card)
    :ok
  end

  # Scenario: A red job with no Owner step

  defgiven ~r/^a Card in Build whose newest commit fails a required check\z/, _, _ do
    card = card_in_build()
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "failure")
    {:ok, %{card: card}}
  end

  # The twin's job log holds only a test result line.
  defgiven ~r/^no failed job's log has a line "OWNER STEP:"\z/, _, _ do
    :ok
  end

  defthen ~r/^Conductor tells the Engineer as before\z/, _, %{card: card} do
    assert FakeAISession.prompts() == [{card, "c0ffee1"}]
    assert open_stop(card) == nil or open_stop(card).cause != "owner-decision"
    :ok
  end

  # Scenario: The Owner did the step

  defgiven ~r/^a Card with an owner-decision Stop for an Owner step\z/, _, _ do
    card = card_in_build()
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.job_log(card, @owner_log)
    Twin.ci(card, "failure")
    ticks(card, 2)
    assert %{cause: "owner-decision"} = open_stop(card)
    {:ok, %{card: card}}
  end

  # The Owner ran the step, and the job runs again on the same commit and passes.
  defwhen ~r/^CI passes on its newest commit\z/, _, %{card: card} do
    Twin.ci(card, "success")
    ticks(card, 2)
    :ok
  end

  defthen ~r/^the Stop ends\z/, _, %{card: card} do
    assert [%{cause: "owner-decision", ended_at: %DateTime{}}] =
             card |> stops() |> Enum.filter(&(&1.cause == "owner-decision"))

    assert FakeAISession.prompts() == []
    :ok
  end

  # A Card in Build whose Engineer runs and waits between turns (conductor#274).
  defp card_in_build do
    card = Twin.add_card("owner-step-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    HookPass.send(card, "Stop", DateTime.truncate(DateTime.utc_now(), :second), %{})
    card
  end

  # The open Stop of the Card, or nil.
  defp open_stop(card), do: card |> stops() |> Enum.find(&is_nil(&1.ended_at))

  defp stops(card) do
    {:ok, stops} = StateKeeper.stops_of(card)
    stops
  end

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, ObanUniqueJob runs each Command picked, and the Clock
  # gives the Card its Stop.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
    StopsPass.run(DateTime.truncate(DateTime.utc_now(), :second))
  end
end
