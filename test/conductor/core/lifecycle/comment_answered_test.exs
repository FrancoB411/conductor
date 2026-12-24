defmodule Conductor.Core.Lifecycle.CommentAnsweredTest do
  @moduledoc """
  The rule "A merge waits until the Engineer ended the turn that read the newest comment" (guides/architecture/
  card-lifecycle.md, "BuildToReview"; conductor#696). The Check `CommentAnswered` keeps the rule on the `Unanswered`
  Fact, and the StateKeeper gives each step of that Fact: the new Comment, the run of its notice, the end of the turn,
  and the restart of Conductor.
  """

  # Not async: the StateKeeper and the test Engineer are named processes, and the jobs go to the shared sandbox.
  use Conductor.DataCase, async: false

  import Conductor.MergeBudgetSteps, only: [restart: 0]

  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Facts.Unanswered
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  @t0 ~U[2026-12-22 15:55:00Z]
  @first %{id: 41, body: "Go.", on: :card}
  @asks %{id: 42, body: "Push the four changes too.", on: :card}

  describe "the Check" do
    test "gives Wait while a Comment is not typed, and while the turn that read it goes on" do
      fact = %Unanswered{card: "c#1", untold: ["comment:42"]}
      assert CommentAnswered.check(%{unanswered: fact}) == :wait

      told = Unanswered.ran(fact, run("notify_engineer", "c#1:input:comment:42"))
      assert told == %Unanswered{card: "c#1", told: ["comment:42"]}
      assert CommentAnswered.check(%{unanswered: told}) == :wait

      # A Card with no unanswered Comment holds no such Fact.
      answered = Facts.put(%{unanswered: told}, Unanswered.turn_ended(told))
      refute Map.has_key?(answered, :unanswered)
      assert CommentAnswered.check(answered) == :pass
    end

    test "gives Pass for a merged pull request, and with no running Engineer" do
      fact = %Unanswered{card: "c#1", untold: ["comment:42"]}
      merged = %PullRequest{card: "c#1", number: 1, head: "abc", merged: true}

      assert CommentAnswered.check(%{unanswered: fact, pull_request: merged}) == :pass
      assert CommentAnswered.check(%{unanswered: Unanswered.engineer(fact, false)}) == :pass
    end

    test "has no fix, so Conductor waits on the Engineer" do
      assert CommentAnswered.fix() == nil
      assert CommentAnswered.outside_work?()
    end
  end

  describe "the Fact" do
    test "a run of another notice, or a run that failed, tells the Engineer nothing of the Comment" do
      fact = %Unanswered{card: "c#1", untold: ["comment:42"]}

      for run <- [
            run("notify_engineer", "c#1:input:comment:4"),
            run("notify_engineer", "c#1:input:comment:42", "failed: :timeout"),
            run("post_checks", "c#1:input:comment:42")
          ],
          do: assert(Unanswered.ran(fact, run) == fact)
    end

    test "a new session of the Engineer reads each Comment on the Card in its first turn" do
      fact = Unanswered.engineer(%Unanswered{card: "c#1", untold: ["comment:42"]}, false)
      assert fact == %Unanswered{card: "c#1", told: ["comment:42"], engineer?: false}

      for command <- ["start_engineer", "restart_engineer"] do
        started = Unanswered.ran(fact, run(command, "c#1:start"))
        assert CommentAnswered.check(%{unanswered: started}) == :wait
      end

      # A start is done too when the session ran already: then the running turn did not read the Comment.
      untold = %Unanswered{card: "c#1", untold: ["comment:42"]}
      assert Unanswered.ran(untold, run("start_engineer", "c#1:start")) == untold

      assert %{told: ["comment:42"]} =
               Unanswered.ran(untold, run("restart_engineer", "c#1:again"))
    end

    test "a restart rebuilds it from each notice that waits, or that ran after the last ended turn" do
      session = %Engineer{card: "c#1", session: "s", hook: "Stop", at: @t0}
      at = DateTime.to_unix(@t0)
      job = &%{fingerprint: "c#1:input:comment:#{&1}", state: &2, at: &3}

      jobs = [
        job.(1, :ran, at - 5),
        job.(2, :ran, at + 5),
        job.(3, :waiting, nil),
        job.(4, :ran, nil),
        %{fingerprint: "c#1:input:text:ab@now", state: :waiting, at: nil}
      ]

      assert Unanswered.of_jobs("c#1", jobs, session) == [
               %Unanswered{card: "c#1", untold: ["comment:3"], told: ["comment:2"]}
             ]

      # The Engineer works: nobody knows whether the turn that read the first Comment ended, so the merge waits.
      working = %{session | hook: "UserPromptSubmit"}
      assert [%{told: ["comment:1"]}] = Unanswered.of_jobs("c#1", [hd(jobs)], working)
      assert Unanswered.of_jobs("c#1", [hd(jobs)], session) == []

      # A turn that ended on an API error answered nothing (conductor#746), whichever error it was.
      for logged_out <- [false, true] do
        failed = %{session | hook: "StopFailure", logged_out: logged_out}
        assert [%{told: ["comment:1"]}] = Unanswered.of_jobs("c#1", [hd(jobs)], failed)
      end
    end
  end

  describe "the notices of the job queue (`Remover.notices/1`)" do
    setup do
      {:ok, card: "conductor##{System.unique_integer([:positive])}"}
    end

    test "Zero: a Card with no notice has none, and another Command or Card does not count", %{
      card: card
    } do
      :ok = CommandJobs.completed(command(:post_checks, card, "x"), @t0)
      :ok = CommandJobs.completed(notice(card <> "0", 1), @t0)
      assert Remover.notices(card) == []
    end

    test "Many: a waiting and a completed notice come in the order of their jobs", %{card: card} do
      :ok = CommandJobs.completed(notice(card, 1), @t0)
      :ok = ObanUniqueJob.enqueue(notice(card, 2), "A test.")

      assert Remover.notices(card) == [
               %{fingerprint: key(card, 1), state: :ran, at: DateTime.to_unix(@t0)},
               %{fingerprint: key(card, 2), state: :waiting, at: nil}
             ]
    end

    test "Exceptions: a discarded notice waits until a later start of the Engineer ran", %{
      card: card
    } do
      :ok = CommandJobs.completed(command(:start_engineer, card, "first"), @t0)
      :ok = CommandJobs.discarded(notice(card, 1), @t0, "no answer")
      assert [%{state: :waiting}] = Remover.notices(card)

      again = command(:restart_engineer, card, "again")
      :ok = ObanUniqueJob.enqueue(again, "A test.")
      assert [%{state: :waiting}] = Remover.notices(card)

      :ok = CommandJobs.done_at(card, "restart_engineer", @t0)
      assert [%{state: :ran}] = Remover.notices(card)
    end

    test "Exceptions: a cancelled notice does not count", %{card: card} do
      :ok = ObanUniqueJob.enqueue(notice(card, 1), "A test.")
      :ok = CommandJobs.cancel(card, "notify_engineer")
      assert [%{state: "cancelled"}] = CommandJobs.of(card, "notify_engineer")
      assert Remover.notices(card) == []
    end
  end

  describe "the merge of a green Card" do
    setup do
      start_supervised!(FakeAISession)
      card = "conductor##{System.unique_integer([:positive])}"
      :ok = FakeAISession.start(card, "The first prompt.")
      :ok = HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go."})
      read_board()
      for fact <- facts(card), do: :ok = StateKeeper.update(fact)
      {:ok, card: card}
    end

    test "waits for the end of the turn that read the Comment, and not for an earlier one", %{
      card: card
    } do
      comment_and_green(card)
      assert waits?(card)

      # The turn that runs since before the Comment ends: the Comment is not typed yet.
      stop(card, 10)
      assert waits?(card)

      Oban.drain_queue(queue: :default, with_scheduled: true)
      assert [{^card, notice}] = FakeAISession.notices()
      assert notice =~ "Push the four changes too."
      assert waits?(card)

      # A subagent's end is no end of the turn.
      prompt(card, 12)
      :ok = HookPass.send(card, "Stop", DateTime.add(@t0, 15), %{"agent_id" => "a1"})
      assert waits?(card)

      stop(card, 20)
      refute waits?(card)
      assert [_merge] = merges(card)
    end

    test "still waits for the same Comment after a restart of Conductor", %{card: card} do
      comment_and_green(card)
      again(card, 5)
      assert waits?(card)

      stop(card, 10)
      Oban.drain_queue(queue: :default, with_scheduled: true)
      prompt(card, 12)
      again(card, 15)
      assert waits?(card)

      stop(card, 20)
      refute waits?(card)

      # The answered Comment holds no merge after the next restart.
      again(card, 25)
      refute waits?(card)
    end

    test "waits for a Comment whose notice Oban discarded, before and after a restart", %{
      card: card
    } do
      comment_and_green(card)
      [job] = CommandJobs.of(card, "notify_engineer")

      discarded = %{
        command: :notify_engineer,
        card: card,
        fingerprint: job.args["fingerprint"]
      }

      :ok = CommandJobs.discarded(discarded, @t0, "no answer")
      stop(card, 10)
      assert waits?(card)

      again(card, 15)
      stop(card, 20)
      assert waits?(card)

      # The Engineer ends: nobody can answer, so the merge goes on.
      :ok = FakeAISession.stop(card)
      :ok = StopsPass.run(DateTime.add(@t0, 25))
      refute waits?(card)
    end

    test "goes on when no Engineer runs", %{card: card} do
      :ok = FakeAISession.stop(card)
      :ok = StopsPass.run(DateTime.add(@t0, 5))
      comment_and_green(card)
      refute waits?(card)
      assert [_merge] = merges(card)
    end

    test "goes on when the Engineer ends with the Comment unread", %{card: card} do
      comment_and_green(card)
      assert waits?(card)
      :ok = FakeAISession.stop(card)
      :ok = StopsPass.run(DateTime.add(@t0, 5))
      refute waits?(card)
    end

    test "does not wait for a Comment that the first read of a Card finds: the Engineer read it at its start" do
      card = "conductor##{System.unique_integer([:positive])}"
      :ok = StateKeeper.update(Comments.of(card, [@first]))
      for fact <- facts(card), do: :ok = StateKeeper.update(fact)
      :ok = StateKeeper.update(green(card))
      refute waits?(card)
    end

    test "does not wait for a Comment that an Engineer, Conductor or a review wrote", %{
      card: card
    } do
      own =
        for {marker, id} <- Enum.with_index(["from=engineer", "from=conductor", "code-review x"]),
            do: %{id: 50 + id, body: "<!-- #{marker} -->", on: :card}

      :ok = StateKeeper.update(Comments.of(card, [@first | own]))
      :ok = StateKeeper.update(green(card))
      refute waits?(card)
    end
  end

  # The Facts of a reversible Card in Build whose pull request passed its code review and whose CI still runs, with one
  # Comment that the Engineer read at its start.
  defp facts(card, comments \\ [@first]),
    do: [
      %Card{card: card, body: CardText.valid()},
      %Column{card: card, column: "Build"},
      %RequiredChecks{card: card, commit: "abc", required: [], reported: []},
      %CodeReview{card: card, commit: "abc", round: 1, verdict: "pass"},
      Comments.of(card, comments),
      %{green(card) | ci: "pending"}
    ]

  defp green(card),
    do: %PullRequest{card: card, number: 1, head: "abc", ci: "success", ci_commit: "abc"}

  # The GitHost Sensor reads a new Comment, and the green CI, in one pass.
  defp comment_and_green(card) do
    :ok = StateKeeper.update(Comments.of(card, [@first, @asks]))
    :ok = StateKeeper.update(green(card))
  end

  # Conductor restarts at `seconds` after @t0, and reads the Card again.
  defp again(card, seconds) do
    :ok = restart()
    read_board()
    for fact <- facts(card, [@first, @asks]), do: :ok = StateKeeper.update(fact)
    :ok = StateKeeper.update(green(card))
    :ok = StopsPass.run(DateTime.add(@t0, seconds))
  end

  # The Engineers Sensor sends its Fact only after the first read of the Board (conductor#689).
  defp read_board, do: :ok = StateKeeper.update(%BuildOrder{order: []})

  defp stop(card, seconds), do: HookPass.send(card, "Stop", DateTime.add(@t0, seconds), %{})

  defp prompt(card, seconds),
    do:
      HookPass.send(card, "UserPromptSubmit", DateTime.add(@t0, seconds), %{
        "prompt" => "Read it."
      })

  # True when the walk stops at CommentAnswered; a Card that waits there has no merge.
  defp waits?(card) do
    waits? = match?(%{stage: :build, check: CommentAnswered}, StateKeeperReads.walk(card))
    if waits?, do: assert(merges(card) == [])
    waits?
  end

  defp merges(card), do: CommandJobs.of(card, "merge_pull_request")

  defp command(name, card, fingerprint),
    do: %{command: name, card: card, fingerprint: fingerprint}

  defp notice(card, id), do: command(:notify_engineer, card, key(card, id))
  defp key(card, id), do: "#{card}:input:comment:#{id}"

  defp run(command, fingerprint, result \\ "done"),
    do: %{card: "c#1", command: command, fingerprint: fingerprint, result: result}
end
