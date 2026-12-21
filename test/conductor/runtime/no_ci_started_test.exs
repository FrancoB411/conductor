defmodule Conductor.Runtime.NoCIStartedTest do
  @moduledoc """
  conductor#122: the StateKeeper times each Card in Build whose newest commit has a required check with no status. Once
  "No CI started after" passes for that commit, the Card's `ci-running` Stop names each such check. The test drives
  the real Gitea Adapter through the Gitea twin, which holds the repo's CI file at the base of the pull request and no status.

  conductor#527: while a job of the newest commit runs, the StateKeeper times no commit. A job that needs other jobs,
  such as `e2e` of `pr-qa.yml`, has no status until those jobs end. That wait is not "No CI started".

  conductor#673: a job that waits for a runner after the other jobs end has no status either. "No CI started after"
  runs from the newest end of a required check, not only from the push.
  """

  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @t0 ~U[2026-12-05 18:00:00Z]

  # "No CI started after": 600 seconds when NO_CI_STARTED_AFTER is not set.
  @no_ci_started_after 600

  @ci_file """
  name: PR QA
  on: pull_request
  jobs:
    test:
      runs-on: ubuntu-latest
  """

  # The shape of `.gitea/workflows/pr-qa.yml`: `e2e` needs the two parts of the end-to-end tests. Gitea gives `e2e` no
  # status until both parts end.
  @needs_ci_file """
  name: PR QA
  on: pull_request
  jobs:
    e2e-1:
      runs-on: ubuntu-latest
    e2e-2:
      runs-on: ubuntu-latest
    e2e:
      runs-on: ubuntu-latest
      needs: [e2e-1, e2e-2]
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: No job of the commit runs
  #   Given a Card in Build whose required check has no status, and no job of the commit reports
  #   When the time "No CI started after" passes
  #   Then the Card's ci-running Stop names the check with no status
  test "a required check with no status past No CI started after is named on the ci-running Stop" do
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    assert StateKeeperReads.walk(card).stage == :build

    # The repo's CI file at the base of the pull request requires one check, and Gitea has no status for it. Gitea saw
    # the push at @t0: "No CI started after" runs from it (conductor#533).
    Twin.open_pull_request(card, "c0ffee1", [], at: @t0)
    [%{merge_base: base}] = Twin.pulls("conductor")
    Twin.commit_tree("conductor", base, %{".gitea/workflows/pr-qa.yml" => @ci_file})

    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed."})
    tick(card)

    # Within the wait, the Stop waits on CI with the Engineer's words.
    StopsPass.run(DateTime.add(@t0, 10))
    assert [%Stop{cause: "ci-running", text: "Pushed."}] = stops(card)

    # The next Clock Fact is still within the wait, so the Stop stays.
    StopsPass.run(DateTime.add(@t0, 60))
    assert [%Stop{cause: "ci-running", text: "Pushed."}] = stops(card)

    # Past No CI started after, a new ci-running Stop names the check with no status.
    StopsPass.run(DateTime.add(@t0, 10 + @no_ci_started_after + 5))

    assert [%Stop{text: "Pushed."}, %Stop{cause: "ci-running", ended_at: nil, text: text}] =
             stops(card)

    assert text ==
             "No CI started on commit c0ffee1 in time: these required checks have no status: " <>
               "PR QA / test (pull_request)."
  end

  # Scenario: A job waits on other jobs of the same run
  #   Given a Card in Build whose CI file has the jobs e2e-1, e2e-2 and e2e, and e2e needs e2e-1 and e2e-2
  #   And Gitea reports e2e-1 as pending, and e2e has no status
  #   When the time "No CI started after" passes
  #   Then the Card's Stop is ci-running, and its text does not start with "No CI started"
  test "a job that needs a pending job of the same run gives no No CI started past No CI started after" do
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)

    Twin.open_pull_request(card, "c0ffee1")
    [%{merge_base: base}] = Twin.pulls("conductor")
    Twin.commit_tree("conductor", base, %{".gitea/workflows/pr-qa.yml" => @needs_ci_file})

    # The Gitea Actions job e2e-1 runs: Gitea reports it as pending. e2e-2 and e2e have no status yet.
    org = Application.fetch_env!(:conductor, Gitea)[:org]

    Twin.post_status(
      card,
      "PR QA / e2e-1 (pull_request)",
      "pending",
      "/#{org}/conductor/actions/runs/7/jobs/1"
    )

    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed."})
    tick(card)
    StopsPass.run(DateTime.add(@t0, 10))
    assert [%Stop{cause: "ci-running", text: "Pushed."}] = stops(card)

    # Past No CI started after, the Stop still waits on CI with the Engineer's words.
    StopsPass.run(DateTime.add(@t0, 10 + @no_ci_started_after + 5))

    assert [%Stop{cause: "ci-running", ended_at: nil, text: text}] = stops(card)
    refute String.starts_with?(text, "No CI started")
  end

  # Scenario: A job waits its turn after the other jobs of the run ended (conductor#673)
  #   Given a Card in Build whose CI file has the jobs e2e-1, e2e-2 and e2e, and e2e needs e2e-1 and e2e-2
  #   And Gitea saw the push 15 minutes ago, e2e-1 and e2e-2 ended 2 minutes ago, and e2e has no status
  #   When a Clock Fact comes
  #   Then the Card's Stop is ci-running, and its text does not start with "No CI started"
  test "a job that waits its turn after the other jobs ended gives no No CI started within its wait" do
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)

    Twin.open_pull_request(card, "c0ffee1", [], at: @t0)
    [%{merge_base: base}] = Twin.pulls("conductor")
    Twin.commit_tree("conductor", base, %{".gitea/workflows/pr-qa.yml" => @needs_ci_file})

    # Both parts ended green 13 minutes after the push. e2e waits for a runner, so Gitea gives it no status, and the
    # combined CI result is green: the guard of conductor#527 does not hold.
    org = Application.fetch_env!(:conductor, Gitea)[:org]
    ended = DateTime.add(@t0, 13 * 60)

    for {part, job} <- [{"e2e-1", 1}, {"e2e-2", 2}] do
      url = "/#{org}/conductor/actions/runs/7/jobs/#{job}"
      Twin.post_status(card, "PR QA / #{part} (pull_request)", "success", url, at: ended)
    end

    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed."})
    tick(card)
    StopsPass.run(DateTime.add(@t0, 10))
    StopsPass.run(DateTime.add(@t0, 15 * 60))

    assert [%Stop{cause: "ci-running", ended_at: nil, text: text}] = stops(card)
    refute String.starts_with?(text, "No CI started")

    # Past the wait from the newest end, e2e is "No CI started".
    StopsPass.run(DateTime.add(ended, @no_ci_started_after + 5))
    assert %Stop{ended_at: nil, text: "No CI started" <> _rest} = List.last(stops(card))
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
