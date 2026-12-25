defmodule Conductor.Features.Conductor516Test do
  # dendral/conductor#516: each stopped state of a Card is true now, and names someone who can end it. Before it, the
  # `stops` table of 2026-12-15 to 2026-12-17 showed a merge-not-run alert after a restart for a merge that Conductor
  # had run (conductor#496), ci-running waits past "No CI started after" that never reached the TechLead (4 h on
  # dendral-dashboard#240), and a branch behind master that waited forever on a job that only master's CI files name
  # (9 h on Dendral-Platform#901). The steps drive one Card through the test GitHost
  # (test/support/adapters/git_host/fake.ex), the test Engineer and the Clock, as conductor#491 does, and restart the
  # StateKeeper as a deploy restarts Conductor.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test turns the TechLead on in the app's config, and the StateKeeper, the test GitHost and the test
  # Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-516.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads

  # The green CI of the Card in Review; the merge budget before 20 merges exist is 10 minutes after it.
  @green_at ~U[2026-12-17 22:32:56Z]
  @merge_budget 600

  # "No CI started after": 600 seconds when NO_CI_STARTED_AFTER is not set.
  @no_ci_started_after 600

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  # The jobs of master's CI files: the branch reports the first only, as Dendral-Platform#901 did.
  @test_job "PR QA / test (pull_request)"
  @new_job "PR QA / e2e (pull_request)"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()

    # The test config starts no TechLead; this test turns it on, as a workstation with no TECH_LEAD has it.
    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)
    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")

    {:ok, board}
  end

  # Scenario: A restart right after a merge

  defgiven ~r/^Conductor merged a Card's pull request and then restarted before the GitHost Sensor read the merge\z/,
           _,
           %{card: card} do
    in_review(card, @green_at)

    # The merge of conductor#496: 10 seconds before the merge budget runs out. The test GitHost still gives the pull
    # request as open, as Gitea did before the GitHost Sensor read the merge.
    head = StateKeeperReads.facts(card).pull_request.head

    CommandJobs.completed(
      %{command: :merge_pull_request, card: card, fingerprint: head, head: head},
      later(@green_at, @merge_budget - 10)
    )

    # The restart holds no Card; the job queue keeps the merge (conductor#545).
    restart()
    assert StateKeeperReads.facts(card) == %{}
    assert CommandJobs.stops_view(card).done == %{merged: head}
    :ok
  end

  defwhen ~r/^Conductor reads the Card\z/, _, %{card: card} do
    start = later(@green_at, @merge_budget + 4)
    MeasuresPass.run(start)
    reconcile()
    read_green(card)
    assert StateKeeperReads.facts(card).pull_request.merged == false
    StopsPass.run(later(@green_at, @merge_budget + 64))
    StopsPass.run(later(@green_at, @merge_budget + 120))
    :ok
  end

  defthen ~r/^the Card has no merge-not-run state, and the Owner gets no alert\z/,
          _,
          %{card: card} do
    assert for(%Stop{cause: "merge-not-run"} = stop <- stops(card), do: stop) == []
    assert jobs(card, "report_delay") == []
    :ok
  end

  # Scenario: No CI started past its wait

  defgiven ~r/^a Card in Build with no CI on its newest commit\z/, _, %{card: card} do
    tech_lead_line("Stop", later(@green_at, -60))
    drag_into_build(card)
    # "No CI started after" runs from the time the Git host saw the push (conductor#533).
    Fake.open_pull_request(card, "commit-1", @green_at)
    Fake.set_ci(card, nil)

    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @green_at, %{"last_assistant_message" => "Pushed commit-1."})
    reconcile()

    :ok =
      StateKeeper.update(%RequiredChecks{
        card: card,
        commit: "commit-1",
        required: [@test_job],
        reported: []
      })

    # The wait on CI is quiet: Conductor types nothing into the TechLead's session.
    pass(later(@green_at, 10))
    assert [%Stop{cause: "ci-running", ended_at: nil}] = stops(card)
    assert typed() == []
    :ok
  end

  defwhen ~r/^the time "No CI started after" passes\z/, _, _context do
    pass(later(@green_at, 10 + @no_ci_started_after + 5))
    pass(later(@green_at, 10 + @no_ci_started_after + 15))
    :ok
  end

  defthen ~r/^the item is on the TechLead's to-do list\z/, _, %{card: card} do
    assert %Stop{cause: "ci-running", text: "No CI started on commit commit-1 in time" <> _} =
             open_stop(card)

    assert [list] = typed()
    assert list =~ "NEW " <> card <> " "
    assert list =~ "No CI started on commit commit-1 in time"
    :ok
  end

  # Scenario: A branch behind master lacks a new required job

  defgiven ~r/^a Card whose branch is behind master, and master's CI files name a job that the branch does not run\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, nil)
    # The code review passed commit-1, so the walk reaches MasterCurrent (conductor#630).
    :ok =
      Fake.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "commit-1", "v1:inputs"))
      )

    reconcile()

    # The GitHost Sensor reads the pull request green on commit-1, behind master-2, whose CI files add a job.
    :ok =
      StateKeeper.update(%RequiredChecks{
        card: card,
        commit: "commit-1",
        required: [@test_job, @new_job],
        reported: [@test_job]
      })

    facts = StateKeeperReads.facts(card)
    :ok = StateKeeper.update(%{facts.pull_request | ci: "success", behind: "master-2"})

    :ok
  end

  defwhen ~r/^Conductor walks the Card\z/, _, %{card: card} do
    # The board reconcile gives the Build order: its Build queue pass picks the update of the branch (conductor#548).
    :ok = StateKeeper.update(%BuildOrder{order: [card]})
    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^RequiredChecksReported passes, and MasterCurrent runs update_branch\z/,
          _,
          %{card: card} do
    assert StateKeeperReads.results(card)[RequiredChecksReported].result == :pass
    assert StateKeeperReads.results(card)[MasterCurrent].result == :fail
    # Conductor runs the update once; the test GitHost holds no master, so it updates nothing.
    assert [_update] = jobs(card, "update_branch")
    assert StateKeeperReads.stage(card) == :build
    :ok
  end

  # The Card goes into Review with green CI on commit-1, after its Engineer's last turn, and the Clock Fact at
  # `green_at` sees it green, as conductor#94 does.
  defp in_review(card, green_at) do
    drag_into_build(card)
    HookPass.send(card, "Stop", later(green_at, -60), %{"last_assistant_message" => "PR open."})
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_passed(card)

    # The code review passed commit-1 in Build, so the Card goes into Review (conductor#630). Nobody merges the pull
    # request in these scenarios, so the test cancels the merge that the walk queues before ObanUniqueJob runs it.
    :ok =
      Fake.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "commit-1", "v1:inputs"))
      )

    :ok = Board.read_all()
    CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    assert StateKeeperReads.stage(card) == :review
    StopsPass.run(green_at)
  end

  # The GitHost Sensor reads the green pull request, with the time that Gitea stamped on its green CI (conductor#537).
  # The test GitHost gives no such time, so the step sends the Fact as the Gitea Adapter gives it.
  defp read_green(card) do
    pull_request = StateKeeperReads.facts(card).pull_request
    :ok = StateKeeper.update(%{pull_request | green_at: DateTime.to_unix(@green_at)})
  end

  # A deploy restarts Conductor: the StateKeeper starts with no Card, and reads the `stops` table and the job queue.
  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  # One Poller pass at `now`, then each Command it picked, as conductor#446 does.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp tech_lead_line("Stop", at),
    do: HookPass.send(:tech_lead, "Stop", at, %{"last_assistant_message" => "Done."})

  # Each text that Conductor typed into the TechLead's session, in order.
  defp typed, do: for({:tech_lead, text} <- FakeAISession.notices(), do: text)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp open_stop(card), do: Enum.find(stops(card), &(&1.ended_at == nil))

  # The Oban jobs of `command` for `card`, from Oban's table.
  defp jobs(card, command),
    do:
      Enum.filter(
        Repo.all(Oban.Job),
        &(&1.args["card"] == card and &1.args["command"] == command)
      )

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
