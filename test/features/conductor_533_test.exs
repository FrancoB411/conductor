defmodule Conductor.Features.Conductor533Test do
  # dendral/conductor#533: a restart of Conductor keeps the end of each wait. "No CI started after" runs from Gitea's
  # push time. The start budget of an Engineer runs from the insert time of its start job in Oban's jobs table. So a
  # deploy no longer gives a stuck Card a fresh 10 or 5 minutes.
  # The scenarios of a push drive the real Gitea Adapter through the Gitea twin, as
  # test/conductor/runtime/no_ci_started_test.exs does. The scenario of a start drives the test GitHost
  # (test/support/adapters/git_host/fake.ex), as the tests of conductor#472 do. Each restart restarts the StateKeeper,
  # as a Deploy does: it reads the saved Card states and session states back.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the GitHost Adapter in the app's config, and the StateKeeper, the test GitHost and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-533.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StartJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # Sat 2026-12-19, 7:00 AM EST.
  @t0 ~U[2026-12-19 12:00:00Z]

  # "No CI started after": 600 seconds when NO_CI_STARTED_AFTER is not set.
  @no_ci_started_after 600

  # The start budget of an Engineer: 300 seconds (config :conductor, Conductor.Core.Stops, start_budget:).
  @start_budget 300

  # The CI file at the base of the pull request: one required job, which never reports.
  @ci_file """
  name: PR QA
  on: pull_request
  jobs:
    test:
      runs-on: ubuntu-latest
  """

  @check "PR QA / test (pull_request)"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    restart()
    :ok
  end

  # Scenario: Conductor restarts while a job has no status

  defgiven ~r/^a Card in Build whose newest push is 9 minutes old, and a required job with no status and no job running\z/,
           _,
           _context do
    card = card_with_pull(later(-9 * 60))

    # Before the restart, the wait has 9 of its 10 minutes behind it: the Stop waits on CI with the Engineer's words.
    StopsPass.run(later(-8 * 60))
    assert [%Stop{cause: "ci-running", text: "Pushed.", ended_at: nil}] = stops(card)
    {:ok, %{card: card, pushed: later(-9 * 60)}}
  end

  defwhen ~r/^Conductor restarts, and 2 minutes pass\z/, _, %{card: card} do
    restart()
    # The StateKeeper reads the Card state that it saved: no Sensor read the Card again yet.
    assert StateKeeperReads.walk(card).stage == :build
    StopsPass.run(@t0)

    # A restart keeps no read, so the Poller reads the Card once before the Stop Rules know its Facts (conductor#600).
    # The new read gives the same push time: the wait does not start again.
    tick(card)
    StopsPass.run(later(2 * 60))
    :ok
  end

  defthen ~r/^the Card's ci-running Stop names the job with no status\z/,
          _,
          %{card: card, pushed: pushed} do
    over = DateTime.add(pushed, @no_ci_started_after)

    assert [%Stop{}, %Stop{cause: "ci-running", ended_at: nil, began_at: ^over, text: text}] =
             stops(card)

    assert text ==
             "No CI started on commit c0ffee1 in time: these required checks have no status: #{@check}."

    :ok
  end

  # Scenario: Conductor restarts while an Engineer starts

  defgiven ~r/^a Card in Build whose start job Oban inserted 4 minutes ago, and whose session sent no hook\z/,
           _,
           _context do
    {:ok, %{card: card}} = BoardActions.start_board()
    StopsPass.run(later(-4 * 60))
    BoardActions.drag_into_build(card)
    assert FakeAISession.running?(card)

    # Oban stamps a job with the wall clock; the scenario's clock runs at @t0.
    inserted = later(-4 * 60)
    :ok = StartJobs.queued_at(card, inserted)
    StopsPass.run(later(-3 * 60))
    assert stops(card) == []
    {:ok, %{card: card, inserted: inserted}}
  end

  defthen ~r/^the Card has an engineer-not-started Stop\z/, _, %{card: card, inserted: inserted} do
    over = DateTime.add(inserted, @start_budget)
    assert [%Stop{cause: "engineer-not-started", ended_at: nil, began_at: ^over}] = stops(card)
    :ok
  end

  # Scenario: A new push starts the wait again

  defgiven ~r/^a Card in Build whose "No CI started" Stop is open\z/, _, _context do
    card = card_with_pull(@t0)
    StopsPass.run(later(10))
    StopsPass.run(later(@no_ci_started_after + 60))

    assert %Stop{text: "No CI started on commit c0ffee1 in time" <> _rest} = open_stop(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Engineer pushes a new commit\z/, _, %{card: card} do
    pushed = later(@no_ci_started_after + 120)
    Twin.push(card, "c0ffee2", "", pushed)
    tick(card)
    {:ok, %{pushed: pushed}}
  end

  defthen ~r/^the wait runs from the time of the new push\z/, _, %{card: card, pushed: pushed} do
    over = DateTime.add(pushed, @no_ci_started_after)

    # Just before the wait of the new push passes, no Stop names the new commit.
    StopsPass.run(DateTime.add(over, -60))
    refute Enum.any?(stops(card), &(&1.text =~ "c0ffee2"))

    StopsPass.run(DateTime.add(over, 60))
    assert %Stop{cause: "ci-running", began_at: ^over, text: text} = open_stop(card)
    assert text =~ "No CI started on commit c0ffee2 in time"
    :ok
  end

  # A Card in Build on the Gitea twin, whose pull request Gitea saw pushed at `pushed`. The CI file at its base requires
  # one check, and Gitea has no status for it. Its Engineer ended its turn.
  defp card_with_pull(pushed) do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)

    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    assert StateKeeperReads.walk(card).stage == :build

    Twin.open_pull_request(card, "c0ffee1", [], at: pushed)
    [%{merge_base: base}] = Twin.pulls("conductor")
    Twin.commit_tree("conductor", base, %{".gitea/workflows/pr-qa.yml" => @ci_file})
    tick(card)

    HookPass.send(card, "Stop", pushed, %{"last_assistant_message" => "Pushed."})
    # The Poller reads the Card after the hook, so the Stop Rules know its Facts (conductor#600).
    tick(card)
    card
  end

  # A restart of Conductor, as a Deploy makes: a new StateKeeper that reads what it saved.
  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp open_stop(card), do: Enum.find(stops(card), &(&1.ended_at == nil))
end
