defmodule Conductor.Features.Conductor531Test do
  # dendral/conductor#531: each Stop takes its Cause from the Check that stops the Card's walk, so a Stop and the walk
  # never disagree on why a Card waits. A branch behind master passes RequiredChecksReported, so the Card waits on no CI
  # job that master added, and the TechLead gets no "No CI started" item for it.
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # as the tests of conductor#122 and conductor#527 do. Step patterns end with \z, never a dollar sign: Gitea's fill
  # changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-531.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A Card whose text passes SpecValid (conductor#199).
  @text CardText.valid(
          story: """
          Feature: The Owner reads the report
            Scenario: The report names the Card
              Given a Card
              When the report runs
              Then the report holds it
          """,
          put: %{
            "Success Criteria" => "- The report names the Card in its first line. Test: unit"
          }
        )

  @t0 ~U[2026-12-19 15:00:00Z]

  # "No CI started after": 600 seconds when NO_CI_STARTED_AFTER is not set.
  @no_ci_started_after 600

  # The CI file of the branch's merge base: one job, `test`, the twin's CI job.
  @ci_file """
  name: PR QA
  on: pull_request
  jobs:
    test:
      runs-on: ubuntu-latest
  """

  # The CI file of the newest master: master added the job `lint`, which the branch does not run.
  @master_ci_file """
  name: PR QA
  on: pull_request
  jobs:
    test:
      runs-on: ubuntu-latest
    lint:
      runs-on: ubuntu-latest
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: A branch behind master lacks a job that master added

  defgiven ~r/^a Card in Build whose CI is green, whose branch is behind master, and whose branch does not run a job that master's CI files name\z/,
           _,
           _ do
    card = build_card("behind")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    [%{merge_base: base}] = Twin.pulls(repo(card))
    Twin.commit_tree(repo(card), base, %{".gitea/workflows/pr-qa.yml" => @ci_file})
    Twin.ci(card, "success")

    # Another Card merges: master moves on, and its CI file names a job that the branch never ran.
    Twin.move_master(card)
    {:ok, %{base: master}} = Gitea.pull_request(card)
    Twin.commit_tree(repo(card), master, %{".gitea/workflows/pr-qa.yml" => @master_ci_file})
    tick(card)

    # The code review runs before the branch update, and the next tick reads its Pass (conductor#630).
    tick(card)

    assert %{stage: :build, check: MasterCurrent} = StateKeeperReads.walk(card)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed."})
    {:ok, %{card: card}}
  end

  defwhen ~r/^the time "No CI started after" passes\z/, _, _context do
    StopsPass.run(DateTime.add(@t0, 10))
    StopsPass.run(DateTime.add(@t0, 10 + @no_ci_started_after + 5))
    :ok
  end

  defthen ~r/^the Card has no ci-running Stop, and the TechLead's to-do list holds no "No CI started" item for it\z/,
          _,
          %{card: card} do
    refute "ci-running" in for(stop <- stops(card), do: stop.cause)

    {:ok, items} = StateKeeper.to_do(:tech_lead)

    refute Enum.any?(
             items,
             &(&1[:card] == card and String.starts_with?(&1[:text] || "", "No CI started"))
           )

    :ok
  end

  # Scenario: CI is red

  defgiven ~r/^a Card in Build whose walk stops at CIGreen, and whose Engineer is idle\z/, _, _ do
    card = build_card("red")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "failure")

    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed."})
    tick(card)
    assert %{stage: :build, check: CIGreen} = StateKeeperReads.walk(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^a Clock Fact comes\z/, _, _context do
    StopsPass.run(DateTime.add(@t0, 10))
    :ok
  end

  defthen ~r/^the Card's Stop has the Cause ci-failed\z/, _, %{card: card} do
    assert [%Stop{cause: "ci-failed", ended_at: nil}] = stops(card)
    :ok
  end

  # Scenario: The code review spent its budget

  defgiven ~r/^a Card in Review whose walk stops at CodeReviewPassed with Fail\z/, _, _ do
    card = build_card("spent")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "success")

    # The third review of the newest commit still blocks: its fix tries are spent.
    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(
          card,
          "A saved review.\n\n<!-- code-review commit=c0ffee1 inputs=saved round=3 blocking=DOD 2 verdict=stop -->"
        )
      )

    tick(card)
    tick(card)

    # The code review is a Check of BuildToReview (conductor#630): a spent budget holds the Card in Build.
    assert %{stage: :build, check: CodeReviewPassed} = StateKeeperReads.walk(card)
    assert StateKeeperReads.results(card)[CodeReviewPassed].result == :fail
    {:ok, %{card: card}}
  end

  # conductor#650: the TechLead reads the spent review and decides.
  defthen ~r/^the Card's Stop has the Cause tech-lead-decision\z/, _, %{card: card} do
    assert [%Stop{cause: "tech-lead-decision", ended_at: nil}] = stops(card)
    :ok
  end

  # Scenario: A blocked Card in Draft

  defgiven ~r/^a Card that the Owner moved into Build, whose walk stops at NoBlockers\z/, _, _ do
    card = Twin.add_card("blocked-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    first = Twin.add_card(repo(card))
    second = Twin.add_card(repo(card))
    Twin.depend(card, first)
    Twin.depend(card, second)
    Twin.move(card, "Build")
    tick(card)

    assert %{stage: :draft, check: NoBlockers} = StateKeeperReads.walk(card)
    {:ok, %{card: card, blockers: [first, second]}}
  end

  defthen ~r/^the Card's Stop has the Cause blocked, and its text names each blocker\z/,
          _,
          %{card: card, blockers: blockers} do
    assert [%Stop{cause: "blocked", ended_at: nil, text: text}] = stops(card)
    for blocker <- blockers, do: assert(text =~ blocker)
    :ok
  end

  # A Card of a repo of its own with @text, which the Owner moved into Build, and which Conductor read once.
  defp build_card(name) do
    card = Twin.add_card("#{name}-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    card
  end

  defp repo(card), do: card |> String.split("#") |> hd()

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)
    Oban.drain_queue(queue: :default)
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
