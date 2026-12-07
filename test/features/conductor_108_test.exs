defmodule Conductor.Features.Conductor108Test do
  # dendral/conductor#108: Conductor reads a cancelled CI run as no result, not as red CI. A close and reopen of a pull
  # request starts a new set of runs on the same commit, and CI's concurrency rule cancels the older set: Gitea writes
  # each cancelled job as a `failure` status, so the combined state of the commit is `failure` while the new set runs.
  # Each step replays answers recorded once from the real Gitea (test/cassettes/gitea_pull_request_*.json), with no
  # network, through the GitHost Sensor, the StateKeeper, the CommandPicker and the test Engineer.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test Engineer are named processes, each step sets Gitea as the GitHost Adapter in
  # the app's config (Conductor.Adapters.GitHost.Gitea.Cassette.with_gitea/2), and ObanUniqueJob writes to the shared
  # sandbox.
  use Cabbage.Feature, async: false, file: "conductor-108.feature"

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea: 2]

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # The walk of a Card that CIEnded stops: Build, with no fix, so the CommandPicker picks no fix Command.
  @waits %{
    stage: :build,
    fix: nil,
    fingerprint: nil,
    check: Conductor.Core.Lifecycle.Checks.CIEnded
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: A newer run cancels an older one

  # Recorded with a read-only call on the pull request of conductor#108, after a close and reopen of the pull request:
  # the jobs of the older runs on its newest commit ended `Canceled after ...`, and the jobs of the newer runs were
  # pending.
  defgiven ~r/^a commit whose older CI run was cancelled and whose newer run is in progress\z/,
           _,
           _ do
    {:ok, %{card: "conductor#108", cassette: "gitea_pull_request_cancelled"}}
  end

  # Scenario: A real failure

  # Recorded with a read-only call on the pull request of conductor#108, after a CI run on its newest commit, which was
  # behind master: the `PR current` job failed, no job was cancelled, and one job was still pending.
  defgiven ~r/^a commit with a check that failed\z/, _, _ do
    {:ok, %{card: "conductor#108", cassette: "gitea_pull_request_failed"}}
  end

  # The Sensor reads the Card two times, as two ticks of the Poller do, so a second read of a red commit shows that
  # Conductor tells the Engineer once. The Card is in Build and its Engineer runs; the column comes after the first
  # read, so the walk never stops at PullRequestOpen and starts no Engineer.
  defwhen ~r/^the GitHost Sensor reads the pull request\z/,
          _,
          %{card: card, cassette: cassette} do
    FakeAISession.start(card, "first prompt")
    :ok = with_gitea(cassette, fn -> GitHost.read(card) end)
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok = with_gitea(cassette, fn -> GitHost.read(card) end)

    # The recorded text of conductor#108 predates the required sections of SpecValid (conductor#199): the TechLead's
    # fix of the text comes before the walk goes on.
    :ok = StateKeeper.update(%Card{card: card, body: CardText.valid()})

    # Gitea recorded pull request 112 as not mergeable, and NoConflicts comes before the CI Checks since conductor#122.
    # The scenario is about the CI result, so the Engineer's merge of master comes before the walk goes on. Gitea also
    # recorded one title with the `WIP:` mark, and NotDraft comes before the CI Checks since conductor#122: the Engineer
    # removes the mark, so the walk stops at CIEnded.
    pull_request = StateKeeperReads.facts(card).pull_request
    title = String.replace_prefix(pull_request.title, "WIP: ", "")
    :ok = StateKeeper.update(%{pull_request | mergeable: true, title: title})

    # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs). TellEngineer reads the
    # failed checks of the red commit from the same recorded answers (conductor#274).
    with_gitea(cassette, fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  defthen ~r/^the Card's CI is pending, and Conductor tells the Engineer nothing\z/,
          _,
          %{card: card} do
    assert StateKeeperReads.facts(card).pull_request.ci == "pending"
    assert StateKeeperReads.walk(card) == @waits
    assert FakeAISession.prompts() == []
    :ok
  end

  defthen ~r/^the Card's CI is red, and Conductor tells the Engineer once\z/, _, %{card: card} do
    pull_request = StateKeeperReads.facts(card).pull_request
    assert pull_request.ci == "failure"
    assert FakeAISession.prompts() == [{card, pull_request.head}]

    # The prompt names the one job that failed, and the address of its log on Gitea (conductor#274); the jobs that
    # passed or still run are not in it.
    assert [{:tell, ^card, prompt}] =
             for({:tell, _card, _text} = tell <- FakeAISession.calls(), do: tell)

    assert prompt =~
             "The failed checks: `PR current / pr-current (pull_request)` (log: http://127.0.0.1:3000/dendral/conductor/actions/runs/17017/jobs/20722)."

    :ok
  end
end
