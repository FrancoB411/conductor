defmodule Conductor.Runtime.NoCIStartedTest do
  @moduledoc """
  conductor#122: the StateKeeper times each Card in Build whose newest commit has a required check with no status. Once
  "No CI started after" passes for that commit, the Card's `ci-running` Stop names each such check. The test drives
  the real Gitea Adapter through the Gitea twin, which holds the repo's CI file at the base of the pull request and no status.
  """

  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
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

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  test "a required check with no status past No CI started after is named on the ci-running Stop" do
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    assert StateKeeperReads.walk(card).stage == :build

    # The repo's CI file at the base of the pull request requires one check, and Gitea has no status for it.
    Twin.open_pull_request(card, "c0ffee1")
    [%{merge_base: base}] = Twin.pulls("conductor")
    Twin.commit_tree("conductor", base, %{".gitea/workflows/pr-qa.yml" => @ci_file})
    tick(card)

    FakeAISession.write_line(
      card,
      FakeAISession.state_line("Stop", @t0, %{"last_assistant_message" => "Pushed."})
    )

    # The first Clock Fact starts the time of the commit; the Stop waits on CI with the Engineer's words.
    StopsPass.run(DateTime.add(@t0, 10))
    assert [%Stop{cause: "ci-running", text: "Pushed."}] = stops(card)

    # The next Clock Fact keeps that time, so the Stop stays.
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
