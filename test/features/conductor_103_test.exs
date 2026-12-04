defmodule Conductor.Features.Conductor103Test do
  # dendral/conductor#103: a Card in Build with no Engineer gets one, even when its pull request is open already. And a
  # commit status that no CI job wrote, such as the old harness's "hold", does not make CI red.
  # Scenario 1 runs the board reconcile on the test GitHost (test/support/adapters/git_host/fake.ex) and the test
  # Engineer (test/support/fake_engineer.ex), then runs the Commands it picked.
  # Scenario 2 replays the real Gitea answers of app-template#28 (test/cassettes/gitea_pull_request_hold.json). The
  # Engineer of conductor#103 recorded them with reads only. The old harness's PR app-template#29 is closed now; its
  # successor app-template#32 has the same branch, and its newest commit has the same statuses: four Gitea Actions
  # checks that passed, and the "hold" status of the old harness that failed.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, ObanUniqueJob writes to
  # the shared sandbox, and scenario 2 names the Gitea module as the GitHost in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-103.feature"

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea: 2]
  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.CheckSteps.CIGreen
  alias Conductor.FakeEngineer
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A Card with an open pull request and no Engineer

  # The pull request is open before the Owner's move into Build, as the old harness left app-template#29, so the
  # first walk of the Card stops at CIGreen and never at PullRequestOpen.
  defgiven ~r/^a Card in Build whose pull request is open and no Engineer runs on it\z/,
           _,
           %{card: card} do
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)
    drag_into_build(card)
    :ok
  end

  defwhen ~r/^the CommandPicker walks the Card\z/, _, _ do
    reconcile()
    reconcile()
  end

  defthen ~r/^Conductor starts its Engineer once, and the Engineer reads the open pull request\z/,
          _,
          %{card: card} do
    assert StateKeeperReads.walk(card).stage == :build

    starts =
      for %Oban.Job{args: %{"command" => "start_engineer", "card" => ^card}} <- Repo.all(Oban.Job),
          do: card

    assert starts == [card]

    # The started Engineer got one first prompt, and that prompt sends it to the pull request that holds the earlier
    # work.
    assert [{^card, prompt}] = FakeEngineer.first_prompts()
    [_repo, number] = String.split(card, "#")

    assert prompt =~
             "A branch */#{number}-* and a pull request whose body says `Closes ##{number}` may hold earlier work"

    :ok
  end

  # Scenario: A status that is not CI does not make CI red

  defgiven ~r/^a pull request whose CI checks all pass, and an old status "hold" that failed\z/,
           _,
           _ do
    {:ok, %{card: "app-template#28"}}
  end

  defwhen ~r/^the GitHost Sensor reads the pull request\z/, _, %{card: card} do
    with_gitea("gitea_pull_request_hold", fn -> GitHost.read(card) end)
    :ok
  end

  defthen ~r/^the Card's CI is green\z/, _, %{card: card} do
    pull_request = StateKeeperReads.facts(card).pull_request
    assert %{number: 32, ci: "success"} = pull_request
    assert CIGreen.check(%{pull_request: pull_request}) == :pass
    :ok
  end
end
