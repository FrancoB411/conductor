defmodule Conductor.Features.Conductor53Test do
  # dendral/conductor#53: Conductor records each Stop of a Card, with its Cause, its start, its end and who ended it.
  # Each step runs the board reconcile on the test GitHost (test/support/adapters/git_host/fake.ex), writes the
  # Engineer's state line into the test Engineer (test/support/fake_ai_session.ex), and runs one Poller pass: the real
  # Engineers Sensor, then a Clock Fact. The step is the Clock: it sends the time, as the Clock Sensor does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-53.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper.Stops
  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads

  # Tue 2026-12-01, 00:13 AM EST: the Engineer of conductor#34 asks the Owner.
  @t0 ~U[2026-12-01 05:13:00Z]
  @question "Do you want one sobelow_skip, or no skip?"
  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A Stop on a person's decision is recorded with its Cause and its end

  defgiven ~r/^the Engineer of a Card ends its turn with a question to the Owner\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => @question})

    # The Board Poller reads the Card after the idle hook: before that read, the Engineer may have opened a pull
    # request, so the Card waits on no person yet (conductor#542).
    reconcile()
    StopsPass.run(later(@t0, 10))
    :ok
  end

  defwhen ~r/^the Owner answers 9 hours later and the Engineer starts a new turn\z/,
          _,
          %{card: card} do
    answered = later(@t0, 9 * 3600)
    HookPass.send(card, "UserPromptSubmit", answered, %{"prompt" => "No skip."})
    StopsPass.run(later(answered, 10))
    {:ok, %{answered: answered}}
  end

  defthen ~r/^Conductor has one Stop for that Card, with its start, end and duration\z/,
          _,
          %{card: card, answered: answered} do
    assert [stop] = stops(card)
    assert {stop.began_at, stop.ended_at} == {@t0, answered}
    assert DateTime.diff(stop.ended_at, stop.began_at) == 9 * 3600
    {:ok, %{stop: stop}}
  end

  # conductor#650: an idle Engineer with no pull request waits on the TechLead; the Owner's prompt ended the Stop.
  defthen ~r/^its Cause is "tech-lead-decision", its text is the Engineer's last message, and it ended by "owner"\z/,
          _,
          %{stop: stop} do
    assert {stop.cause, stop.text, stop.ended_by} == {"tech-lead-decision", @question, "owner"}
    :ok
  end

  # Scenario: A green pull request that nobody merges is a Stop

  defgiven ~r/^a Card in Review whose pull request has green CI\z/, _, %{card: card} do
    drag_into_build(card)
    # The Engineer opens the pull request and ends its turn; then CI passes.
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    Fake.ci_passed(card)
    reconcile_unmerged(card)
    assert StateKeeperReads.stage(card) == :review

    # Gitea stamps the green CI at the first pass: the Time budget starts. The Measures Sensor reads no merges, so the
    # budget is 10 minutes (conductor#537).
    green_at(card, later(@t0, 60))
    MeasuresPass.run(later(@t0, 60))
    assert stops(card) == []
    :ok
  end

  defwhen ~r/^the pull request is not merged within the Time budget of MergePullRequest\z/,
          _,
          _context do
    StopsPass.run(later(@t0, 60 + 9 * 60))
    StopsPass.run(later(@t0, 60 + 10 * 60))
  end

  defthen ~r/^Conductor has one open Stop for that Card with the Cause "merge-not-run"\z/,
          _,
          %{card: card} do
    assert [%Stop{cause: "merge-not-run", ended_at: nil, began_at: began}] = stops(card)
    assert began == later(@t0, 60 + 10 * 60)
    :ok
  end

  # Scenario: A closed Card whose Engineer session still runs is a Stop

  defgiven ~r/^a Card that is closed\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_passed(card)
    reconcile()
    Fake.owner_merges(card)
    reconcile()
    assert StateKeeperReads.stage(card) == :done
    still_runs(card)
    :ok
  end

  defwhen ~r/^its Engineer's tmux session still runs on the next Poller pass\z/,
          _,
          %{card: card} do
    assert FakeAISession.running?(card)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Merged."})
    StopsPass.run(later(@t0, 10))
  end

  defthen ~r/^Conductor has one open Stop for that Card with the Cause "session-not-ended"\z/,
          _,
          %{card: card} do
    assert [%Stop{cause: "session-not-ended", ended_at: nil}] = stops(card)
    :ok
  end

  # Scenario: A Stop changes nothing on the Card

  defgiven ~r/^a Card with an open Stop\z/, _, %{card: card} do
    # No pull request yet: the idle Engineer waits for a person, the TechLead (conductor#121, conductor#650). Before
    # conductor#492 a pull request with no CI gave a no-reason Stop, which no Card state gives now.
    drag_into_build(card)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Done."})

    # The Board Poller reads the Card after the idle hook: before that read, the Engineer may have opened a pull
    # request, so the Card waits on no person yet (conductor#542).
    reconcile()
    StopsPass.run(later(@t0, 10))
    assert [%Stop{cause: "tech-lead-decision", ended_at: nil}] = stops(card)
    {:ok, %{before: outside_world(card)}}
  end

  # Records a Stop, updates it (the Engineer worked by itself and stopped again), and ends it. Its words do not count
  # (conductor#94), so the second Stop is tech-lead-decision too (conductor#650), and the Owner's prompt ends it.
  defwhen ~r/^Conductor records, updates or ends the Stop\z/, _, %{card: card} do
    StateKeeperReads.subscribe_to_events()

    HookPass.send(card, "Stop", later(@t0, 60), %{"last_assistant_message" => @question})
    reconcile()

    StopsPass.run(later(@t0, 70))

    HookPass.send(card, "UserPromptSubmit", later(@t0, 120), %{"prompt" => "Yes."})

    StopsPass.run(later(@t0, 130))
  end

  defthen ~r/^Conductor runs no Command, moves no Card and writes no comment because of the Stop\z/,
          _,
          %{card: card, before: before} do
    assert [{"tech-lead-decision", "engineer"}, {"tech-lead-decision", "owner"}] =
             for(stop <- stops(card), do: {stop.cause, stop.ended_by})

    # Only the Events of this Card: the StateKeeper is one process for all tests, and still holds the Cards of earlier
    # tests. Such a Card in Build gets its own Stop at the first pass, and that Stop shows 2 minutes later.
    refute_received {:event, %{card: ^card}}

    # The test GitHost has no comment call: a moved Card, a label or a merge is each Conductor's write there.
    assert outside_world(card) == before
    :ok
  end

  # Given the three Stops of the Card's text (Tue 2026-12-01), replayed from Facts and state lines, when Conductor
  # reads them, then it records each with its Cause (Success Criterion 1).
  test "the three Stops of the Card are recorded with their Causes", %{card: card34} do
    %{card: card33} = new_card()
    %{card: card42} = new_card()

    # conductor#34: the Owner's menu choice, with no question mark, then a green pull request that nobody merges.
    drag_into_build(card34)

    menu =
      "Two ways to clear the sobelow finding:\n\n1) One sobelow_skip on the line.\n2) No skip: a fixed path."

    HookPass.send(card34, "Stop", @t0, %{"last_assistant_message" => menu})

    # conductor#33: it waits for the merge of conductor#34, with no pull request of its own: since conductor#121 an idle
    # Engineer of a Card in Build with no pull request waits for a person.
    drag_into_build(card33)
    waits = "PR 50 holds the branch of conductor#34, so it waits for that merge."
    HookPass.send(card33, "Stop", @t0, %{"last_assistant_message" => waits})
    # conductor#42: merged and closed, with its session still running.
    drag_into_build(card42)
    Fake.open_pull_request(card42, "commit-1")
    Fake.ci_passed(card42)
    reconcile()
    Fake.owner_merges(card42)
    reconcile()
    still_runs(card42)
    HookPass.send(card42, "Stop", @t0, %{"last_assistant_message" => "Merged."})
    StopsPass.run(later(@t0, 10))

    # 9:05 AM EST: the Owner answers. 9:08 AM: the Engineer pushes and ends its turn.
    answered = ~U[2026-12-01 14:05:00Z]

    HookPass.send(card34, "UserPromptSubmit", answered, %{"prompt" => "No skip."})

    StopsPass.run(later(answered, 10))
    pushed = ~U[2026-12-01 14:08:00Z]

    HookPass.send(card34, "Stop", pushed, %{"last_assistant_message" => "Pushed."})

    Fake.open_pull_request(card34, "commit-1")
    Fake.ci_passed(card34)
    reconcile_unmerged(card34)
    green_at(card34, later(pushed, 120))
    MeasuresPass.run(later(pushed, 120))
    StopsPass.run(~U[2026-12-01 14:35:00Z])

    assert causes(card34) == [{"tech-lead-decision", "owner"}, {"merge-not-run", nil}]
    assert causes(card33) == [{"tech-lead-decision", nil}]
    assert [%Stop{text: ^waits}] = stops(card33)

    # Since conductor#58 Conductor ends the session of a Card in Done. Its Stop Command ran once, and the session still
    # runs: the job queue keeps that done Command while the session runs, so the Stop stays open for the TechLead
    # (conductor#545), as for a closed Card in any other column.
    assert causes(card42) == [{"session-not-ended", nil}]
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)

  # The board reconcile of a green Card that nobody merges. The code review passed commit-1 in Build, so the Card goes
  # into Review, and the walk queues the merge at once (conductor#630). The test cancels that merge before
  # ObanUniqueJob runs it: no merge runs and no failed Command shows.
  defp reconcile_unmerged(card) do
    :ok =
      Fake.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "commit-1", "v1:inputs"))
      )

    :ok = Board.read_all()
    CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    :ok
  end

  # The GitHost Sensor reads the Card's green pull request with the time that Gitea stamped on its green CI
  # (conductor#537). The test GitHost gives no such time, so the step sends the Fact as the Gitea Adapter gives it.
  # A new pull request Fact gives the merge a new fingerprint, so the walk queues it again; nobody merges in these
  # steps (conductor#630).
  defp green_at(card, at) do
    pull_request = StateKeeperReads.facts(card).pull_request
    :ok = StateKeeper.update(%{pull_request | green_at: DateTime.to_unix(at)})
    CommandJobs.cancel(card, "merge_pull_request")
  end

  # Since conductor#478 the Card's end runs the Stop Command at once, which ends the test Engineer. A session that still
  # runs after the end is one whose end failed, or a session that a person started again: the test Engineer starts
  # again, as the Engineers Sensor then finds it.
  defp still_runs(card) do
    refute FakeAISession.running?(card)
    :ok = FakeAISession.start(card, "the first prompt")
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    %{card: card}
  end

  defp causes(card), do: for(stop <- stops(card), do: {stop.cause, stop.ended_by})

  # What Conductor wrote to the outside world for `card`: its moves, labels and merges, the Engineer's calls and the
  # Commands that ObanUniqueJob holds.
  defp outside_world(card) do
    jobs = Repo.all(from(job in Oban.Job, select: job.args)) |> Enum.filter(&(&1["card"] == card))
    {Fake.moves(card), Fake.labels(card), Fake.merges(card), FakeAISession.calls(), jobs}
  end

  # The Stops of `card`, from a read that must not fail.
  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
