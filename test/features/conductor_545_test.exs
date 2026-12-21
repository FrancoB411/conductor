defmodule Conductor.Features.Conductor545Test do
  # dendral/conductor#545: Conductor rebuilds its state after a restart from Gitea and the job queue. It starts with no
  # Card, reads each done Command from Oban's jobs table, rebuilds each request to run a Check again from its fix job,
  # and Oban's Lifeline puts back a job that an old copy left running after 12 minutes. The steps restart the
  # StateKeeper as a Deploy restarts Conductor. Scenarios of the Stops drive one Card through the test GitHost
  # (test/support/adapters/git_host/fake.ex) and the Clock, as conductor#516 does. Scenarios of a request to run
  # CodeReviewPassed again drive the real Gitea Adapter through the Gitea twin, as conductor#473 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the GitHost Adapter in the app's config, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-545.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.MergeBudgetSteps, only: [restart: 0]
  import Conductor.Test.APIRequests, only: [clock_fact: 1]
  import Ecto.Query, only: [from: 2]
  import Phoenix.ConnTest, only: [json_response: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.DeployWorld
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Conductor.Test.APIRequests
  alias Conductor.Test.CardText

  # The green CI of a Card in Review; the merge budget before 20 merges exist is 10 minutes after it.
  @green_at ~U[2026-12-18 14:00:00Z]
  @merge_budget 600

  # The acting budget (`config :conductor, Conductor.Core.Stops, acting_budget:`): 10 minutes.
  @acting_budget 600

  # The time of each scenario of the Stops.
  @t0 ~U[2026-12-18 15:00:00Z]

  # The Oban of the new copy in the scenario of the hand-over, with its own name, on the test database.
  @oban Conductor.Features.Conductor545Test.Oban

  @story """
  Feature: The Owner reads the report
    Scenario: The report names the Card
      Given a Card
      When the report runs
      Then the report holds it
  """

  # A Card whose text passes SpecValid (conductor#199), with the Definition of Done line that the review fails.
  @text CardText.valid(
          story: @story,
          put: %{
            "Success Criteria" =>
              "- The report names the Card in its first line. Test: unit\n- The report lists each test of the Card. Test: unit"
          }
        )

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # A verified Fail on DOD 2: its quote is the DOD 2 line, and it names a new line of the diff.
  @fail_dod_2 """
  | Row | Result | Quote | Where | Reason |
  | --- | --- | --- | --- | --- |
  | DOD 1 | Pass | | | |
  | DOD 2 | Fail | The report lists each test of the Card. | lib/report.ex:2 | It lists the Card only. |
  | SCORE | 6 | | | The list of tests is missing. |
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A restart while a merge is done but not read

  defgiven ~r/^a Card in Review whose merge_pull_request job completed, and the GitHost Sensor has not read the merge\z/,
           _,
           %{card: card} do
    in_review(card)

    # Conductor merged the head a minute after the green CI. The test GitHost still gives the pull request as open, as
    # Gitea did before the GitHost Sensor read the merge.
    head = StateKeeperReads.facts(card).pull_request.head

    CommandJobs.completed(
      %{command: :merge_pull_request, card: card, fingerprint: head, head: head},
      later(@green_at, 60)
    )

    :ok
  end

  defwhen ~r/^Conductor starts empty\z/, _, %{card: card} do
    start = later(@green_at, 120)
    empty_start(start)
    read_green(card)
    # The Measures Sensor reads no merges, so the merge budget is 10 minutes.
    MeasuresPass.run(later(start, 1))
    StopsPass.run(later(@green_at, @merge_budget + 60))
    StopsPass.run(later(start, @merge_budget + 60))
    :ok
  end

  defthen ~r/^the Card gets no merge-not-run or owner-decision Stop\z/, _, %{card: card} do
    assert StateKeeperReads.stage(card) == :review
    assert causes(card) -- ["merge-not-run", "owner-decision"] == causes(card)
    :ok
  end

  # Scenario: A restart while a Card waits on Conductor's next Command

  defgiven ~r/^a Card that no Rule names, whose newest acting job completed 8 minutes ago, with an acting budget of 10 minutes\z/,
           _,
           %{card: card} do
    # As conductor#496: the Card's Engineer ran in an earlier Build and ended, and the Card went back to Draft.
    # ObanUniqueJob keeps that start, so the Build queue neither holds the Card nor starts its Engineer at once. The
    # Owner's grant moved the Card into Build again: no Rule names what the Card waits on.
    StopsPass.run(later(@t0, -3600))
    drag_into_build(card)
    :ok = CommandJobs.done_at(card, "start_engineer", later(@t0, -3600))
    FakeAISession.stop(card)
    Fake.move(card, "Draft")
    reconcile()
    assert StateKeeperReads.stage(card) == :draft

    :ok = CommandJobs.grant_into_build(card)
    assert StateKeeperReads.stage(card) == :build
    :ok = CommandJobs.done_at(card, "move_into_build", later(@t0, -8 * 60))
    assert causes(card) == []
    :ok
  end

  defwhen ~r/^Conductor starts empty and 3 minutes pass\z/, _, _context do
    empty_start(@t0)
    reconcile()
    for seconds <- [60, 2 * 60, 3 * 60], do: clock_fact(later(@t0, seconds))
    :ok
  end

  defthen ~r/^the Card has a conductor-error Stop from the end of the acting budget\z/,
          _,
          %{card: card} do
    over = later(@t0, -8 * 60 + @acting_budget)
    assert %Stop{cause: "conductor-error", began_at: ^over, text: text} = open_stop(card)
    # The text names the time of the newest Command, which the job queue holds.
    assert text =~ "`move_into_build`"
    assert text =~ Conductor.Core.OwnerTime.format(later(@t0, -8 * 60))
    :ok
  end

  # Scenario: A restart repeats no Command

  defgiven ~r/^a Card in Build that did not change while Conductor was down\z/, _, %{card: card} do
    clock_fact(@t0)
    drag_into_build(card)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    reconcile()
    reconcile()
    assert StateKeeperReads.stage(card) == :build
    assert card in FakeAISession.starts()
    {:ok, %{jobs: jobs(card)}}
  end

  defwhen ~r/^Conductor starts empty and the Board Sensor reads the Card\z/, _, _context do
    empty_start(later(@t0, 60))
    reconcile()
    reconcile()
    :ok
  end

  defthen ~r/^the job queue runs no Command again for the Card\z/, _, %{card: card, jobs: jobs} do
    assert StateKeeperReads.stage(card) == :build
    assert jobs(card) == jobs
    assert FakeAISession.starts() == [card]
    :ok
  end

  # Scenario: A restart while a requested review waits

  defgiven ~r/^the TechLead asked to run CodeReviewPassed of a Card again, and its review job waits in Oban\z/,
           _,
           _context do
    {:ok, asked(failed_review())}
  end

  defwhen ~r/^Conductor restarts and reads the Card\z/, _, %{card: card} do
    restart()
    read(card)
    :ok
  end

  defthen ~r/^the Card stays in Build with the stop of CodeReviewPassed, and no Fresh Start runs\z/,
          _,
          %{card: card, again: again} do
    assert %{stage: :build, check: CodeReviewPassed, again: ^again} = StateKeeperReads.walk(card)
    assert StateKeeperReads.facts(card).run_again == %{CodeReviewPassed => again}

    # The request picks its review again, which the job queue drops, and no Fresh Start: one job of each.
    Oban.drain_queue(queue: :default)
    assert [%{state: "completed", args: %{"again" => ^again}}] = review_jobs(card, again)
    assert length(CommandJobs.of(card, "fresh_start")) == 1
    assert length(FakeAISession.fresh_start_prompts()) == 1
    :ok
  end

  # Scenario: The answer of the request comes after the restart

  defgiven ~r/^the restart of the scenario above\z/, _, _context do
    %{card: card} = context = asked(failed_review())
    restart()
    read(card)
    {:ok, context}
  end

  defwhen ~r/^the review job posts a failed review that names the time of the request\z/,
          _,
          %{card: card, again: again} do
    FakeReviewer.answer(card, @fail_dod_2)
    Oban.drain_queue(queue: :default)
    assert [_first, review] = reviews(card)
    assert review =~ "round=2 blocking=DOD 2 verdict=fail"
    assert review =~ "again=#{again}"
    ticks(card, 2)
    :ok
  end

  defthen ~r/^the Engineer gets one Fresh Start keyed with the time of the request\z/,
          _,
          %{card: card, again: again} do
    assert [{^card, _first}, {^card, second}] = FakeAISession.fresh_start_prompts()
    assert second =~ "code-review comment of commit c0ffee1"
    assert [_first, %{args: %{"again" => ^again}}] = CommandJobs.of(card, "fresh_start")

    # A later tick runs nothing again: the review answered the request.
    ticks(card, 2)
    assert length(FakeAISession.fresh_start_prompts()) == 2
    refute Map.has_key?(StateKeeperReads.facts(card), :run_again)
    :ok
  end

  # Scenario: An old copy leaves a review job running

  defgiven ~r/^a review_code job that the old copy left in the state executing at a hand-over\z/,
           _,
           %{card: card} do
    {:ok, %{job: executing(card, "c0ffee1"), young: executing(card, "c0ffee2")}}
  end

  defwhen ~r/^12 minutes pass after the job started\z/, _, %{job: job, young: young} do
    # The old copy tried the job 12 minutes and 5 seconds ago, and the younger job 11 minutes and 50 seconds ago.
    tried(job, -(12 * 60 + 5))
    tried(young, -(11 * 60 + 50))

    # The new copy, with the Lifeline of the app, which runs each 50 ms here, and runs no queue.
    config =
      Application.fetch_env!(:conductor, Oban)
      |> Keyword.merge(name: @oban, queues: [], testing: :disabled)
      |> Keyword.update!(:lifeline, &Keyword.put(&1, :interval, 50))

    start_supervised!(%{id: @oban, start: {Oban, :start_link, [config]}, type: :supervisor})

    DeployWorld.eventually(
      fn -> state(job) == "available" end,
      "Lifeline did not put the job back"
    )

    :ok
  end

  defthen ~r/^Oban puts the job back, and the new copy runs it\z/, _, %{job: job, young: young} do
    assert state(young) == "executing"
    Oban.drain_queue(queue: :default)
    assert %{attempt: 2} = rerun = Repo.get!(Oban.Job, job.id)
    refute rerun.state in ["executing", "available"]
    :ok
  end

  # Scenario: A restarted Engineer ends the ask to end its session

  defgiven ~r/^Conductor asked to end a Card's session, and then a restart_engineer job completed with "done"\z/,
           _,
           %{card: card} do
    clock_fact(later(@t0, -600))
    drag_into_build(card)
    assert FakeAISession.running?(card)

    # The ask to end the session, then the TechLead's restart of the Engineer: both done before the restart.
    CommandJobs.completed(
      %{command: :stop_engineer, card: card, fingerprint: card <> ":stop_engineer"},
      later(@t0, -300)
    )

    CommandJobs.completed(
      %{command: :restart_engineer, card: card, fingerprint: card <> ":restart-1"},
      later(@t0, -200)
    )

    # The Owner closes the Card: its work is over, and its restarted session runs.
    Fake.move(card, "Done")
    :ok
  end

  defwhen ~r/^Conductor starts empty and gives the Stops\z/, _, _context do
    empty_start(@t0)
    reconcile()
    StopsPass.run(later(@t0, 10))
    StopsPass.run(later(@t0, 20))
    :ok
  end

  defthen ~r/^the Card gets no session-not-ended Stop\z/, _, %{card: card} do
    assert FakeAISession.running?(card)
    refute "session-not-ended" in causes(card)
    :ok
  end

  # Beyond the scenarios: the Success Criteria of conductor#545.

  # Code/technical: the same Facts and stored jobs give the same `:run_again` Fact after a warm start and after an
  # empty start.
  test "the StateKeeper rebuilds the request to run a Check again from the stored fix job" do
    %{card: card, again: again} = asked(failed_review())
    warm = StateKeeperReads.facts(card)[:run_again]

    restart()
    assert StateKeeperReads.facts(card) == %{}
    read(card)

    assert warm == %{CodeReviewPassed => again}
    assert StateKeeperReads.facts(card)[:run_again] == warm
  end

  # The Card goes into Review with green CI on commit-1, after its Engineer's last turn, as conductor#516 does.
  defp in_review(card) do
    clock_fact(later(@green_at, -120))
    drag_into_build(card)
    HookPass.send(card, "Stop", later(@green_at, -60), %{"last_assistant_message" => "PR open."})
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_passed(card)
    reconcile()

    # The code review runs in Build right after the green CI, and the next read finds its Pass (conductor#630). The
    # read picks the merge, and runs no Command.
    :ok = Sensors.Board.read_all()
    assert StateKeeperReads.stage(card) == :review
  end

  # The GitHost Sensor reads the green pull request, with the time that Gitea stamped on its green CI (conductor#537).
  # The test GitHost gives no such time, so the step sends the Fact as the Gitea Adapter gives it.
  defp read_green(card) do
    reconcile()
    pull_request = StateKeeperReads.facts(card).pull_request
    :ok = StateKeeper.update(%{pull_request | green_at: DateTime.to_unix(@green_at)})
  end

  # Conductor starts with no Card, as each start does, and its first Clock Fact comes at `at`.
  defp empty_start(at) do
    restart()
    assert StateKeeperReads.facts("any#1") == %{}
    assert :sys.get_state(StateKeeper).cards == %{}
    clock_fact(at)
  end

  # A Card of the Gitea twin in Build whose code review failed on its newest commit, so that Conductor gave its
  # Engineer one Fresh Start, as conductor#473 does.
  defp failed_review do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeReviewer)
    Conductor.Test.APIRequests.clock_fact()

    card = Twin.add_card("again-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    # The Engineer ends its turn, so a Fresh Start types at once (conductor#274).
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")
    FakeReviewer.answer(card, @fail_dod_2)
    ticks(card, 3)

    assert StateKeeperReads.stage(card) == :build
    assert [{^card, _prompt}] = FakeAISession.fresh_start_prompts()
    card
  end

  # The TechLead asks to run CodeReviewPassed of `card` again through the Endpoint. The StateKeeper keeps the request,
  # and its review job waits in Oban.
  defp asked(card) do
    reply = APIRequests.run_check_again(card, "CodeReviewPassed")
    assert %{"ran_again" => "CodeReviewPassed"} = json_response(reply, 202)
    assert %{CodeReviewPassed => again} = StateKeeperReads.facts(card).run_again
    assert [%{state: "available"}] = review_jobs(card, again)
    %{card: card, again: again}
  end

  # The review jobs of `card` that answer the request at `again`.
  defp review_jobs(card, again),
    do: for(%{args: %{"again" => ^again}} = job <- CommandJobs.of(card, "review_code"), do: job)

  defp reviews(card), do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    read(card)
    Oban.drain_queue(queue: :default)
  end

  # The Board Sensor and the GitHost Sensor read `card`, and no Command runs yet.
  defp read(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
  end

  # A review_code job of `card` at `head`, which the old copy tried once and left executing at its hand-over.
  defp executing(card, head) do
    {:ok, job} =
      Oban.insert(
        ObanUniqueJob.new(%{
          command: "review_code",
          card: card,
          fingerprint: head,
          head: head,
          card_text: CardText.valid(),
          reason: "A test of conductor#545 keeps it."
        })
      )

    tried(job, 0)
    job
  end

  # The old copy tried `job` `seconds` from now, and the job still runs.
  defp tried(job, seconds),
    do:
      Repo.update_all(
        from(row in Oban.Job, where: row.id == ^job.id),
        set: [
          state: "executing",
          attempt: 1,
          attempted_at: DateTime.add(DateTime.utc_now(), seconds),
          attempted_by: ["old-copy"]
        ]
      )

  defp state(job), do: Repo.get!(Oban.Job, job.id).state

  # Each job of `card` with its Command, its state and its attempt.
  defp jobs(card),
    do:
      for(
        job <- Repo.all(Oban.Job),
        job.args["card"] == card,
        do: {job.id, job.args["command"], job.state, job.attempt}
      )

  defp all_stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp causes(card), do: for(stop <- all_stops(card), do: stop.cause)
  defp open_stop(card), do: Enum.find(all_stops(card), &(&1.ended_at == nil))

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
