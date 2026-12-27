defmodule Conductor.Core.StopsTest do
  # conductor#53: the Rules that give a Card's Stop its Cause, and the changes to the open Stop on each Clock Fact.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.FailedCommands
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.NotDraft
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Core.OwnerTime
  alias Conductor.Core.Stops
  alias Conductor.Core.Stops.Known
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder

  @now ~U[2026-12-01 14:00:00Z]
  @before ~U[2026-12-01 13:00:00Z]
  # The end of the acting budget after `@before` (conductor#492): a Card that no Rule names gets `conductor-error` then.
  @past ~U[2026-12-01 13:10:00Z]

  defp engineer(hook, fields \\ []),
    do:
      struct!(
        Engineer,
        [card: "conductor#1", session: "card-conductor-1", hook: hook, at: @before] ++ fields
      )

  # A view of the Card, with `over` as `Conductor.Core.Work.over/2` gives it for the Stage: `:done` in Done, and
  # `:not_open` for a Card that the StateKeeper holds no Facts of (Stage nil), unless the fields name it. The Card's
  # newest done Command ran at `@before` (`acted`, from the job queue: conductor#496, conductor#545).
  defp view(fields) do
    fields = Map.new(fields)
    stage = Map.get(fields, :stage, :build)

    %{
      stage: stage,
      over: over(stage),
      ci: nil,
      engineer: nil,
      green_since: nil,
      conductor_error: nil,
      acted: %{command: "move_card", at: @before}
    }
    |> Map.merge(fields)
    |> then(&Map.put(&1, :stopped_at, stopped_at(&1)))
    |> Map.delete(:review_spent?)
  end

  # The Check that stops the walk of a Card with the Facts of `fields`, and its result (conductor#531), unless the
  # fields name it: `Conductor.Core.Lifecycle.walk/3` stops at the first Check that does not pass, in this order. A
  # spent code review (`review_spent?`) is a review of the newest commit that still blocks after its last fix try.
  defp stopped_at(%{stopped_at: at}), do: at

  defp stopped_at(%{stage: :draft} = fields) do
    cond do
      Map.get(fields, :blockers, []) != [] -> {NoBlockers, :fail}
      Map.get(fields, :spec, []) != [] -> {SpecValid, :fail}
      true -> nil
    end
  end

  defp stopped_at(%{stage: :build, unreported: %{}}), do: {RequiredChecksReported, :wait}
  defp stopped_at(%{stage: :build, ci: "pending"}), do: {CIEnded, :wait}

  defp stopped_at(%{stage: :build, ci: nil, pull: pull}) when is_integer(pull),
    do: {CIEnded, :wait}

  defp stopped_at(%{stage: :build, ci: ci}) when ci in ["failure", "error"], do: {CIGreen, :fail}

  defp stopped_at(%{review_spent?: true}), do: {CodeReviewPassed, :fail}
  defp stopped_at(_fields), do: nil

  defp over(nil), do: :not_open
  defp over(:done), do: :done
  defp over(_stage), do: nil

  defp open(cause, began_at), do: %{cause: cause, began_at: began_at}

  # A Card whose work is over (Done, off the Board, or its issue closed in any column) with no session, and any state
  # that a later Rule reads. A Card unknown to the StateKeeper is unknown, not over (conductor#542).
  defp closed_view do
    gen all(
          stage <- member_of([nil, :draft, :build, :review, :done]),
          over <- member_of([:done, :off_board, :closed]),
          state <- later_state()
        ) do
      view([stage: stage, over: over] ++ Map.to_list(state))
    end
  end

  # Each field that a Rule after Rule 1 reads, with a value that matches that Rule and one that does not.
  defp later_state do
    refusal = %Refusal{
      card: "conductor#1",
      tool: "Bash",
      command: "git push --force",
      reason: "denied",
      at: DateTime.to_unix(@before)
    }

    blocker = %{card: "conductor#2", title: "B", column: "Draft", since: nil}

    fixed_map(%{
      ci: member_of([nil, "pending", "success", "failure", "error"]),
      green_since: member_of([nil, @before]),
      conductor_error: member_of([nil, "The Command `review_code` failed."]),
      review_spent?: boolean(),
      spec: member_of([[], ["no section ### Story"]]),
      refused: member_of([nil, refusal]),
      blockers: member_of([[], [blocker]]),
      unlinked: member_of([nil, %{card: "conductor#1", pull: 3}]),
      unreported: member_of([nil, %{commit: "c0ffee1", checks: ["ci"], over: @before}]),
      pull: member_of([nil, 3]),
      irreversible?: boolean(),
      waiting?: boolean()
    })
  end

  # The Cause of a new Stop of the Card of `view` at `now`, with its start: nil when the Card moves.
  defp cause(view, now) do
    case Stops.changes(nil, view, now) do
      [{:start, %{cause: cause, began_at: began_at}}] -> {cause, began_at}
      [] -> nil
    end
  end

  describe "the Rules" do
    # Zero: a Card that no Engineer runs on and that is not in Build or Review is not stopped.
    test "Zero: a Card in Draft or Done with no session is not stopped" do
      assert cause(view(stage: :draft), @now) == nil
      assert cause(view(stage: :done), @now) == nil
    end

    # conductor#199: a Card the Owner moved into Build whose text breaks a rule stays in Draft, and waits on the
    # TechLead's fix of the text. Since conductor#122 it has a budget of 30 minutes, after which it is a Delay.
    test "a Card held in Draft by SpecValid is spec-invalid, and its text names each broken rule" do
      spec = ["no section ### Story", ~s(Scenario "One" has no Then step)]

      assert [{:start, %{cause: "spec-invalid", began_at: @now, text: text}}] =
               Stops.changes(nil, view(stage: :draft, spec: spec), @now)

      assert text ==
               ~s(The Card's text breaks these rules: no section ### Story; Scenario "One" has no Then step.)

      assert Stops.time_left(open("spec-invalid", @before), @now) == 1800 - 3600
      assert Stops.words("spec-invalid") == "Card spec invalid"

      # Zero: a Card in Draft whose text breaks no rule is not stopped.
      assert cause(view(stage: :draft, spec: []), @now) == nil
    end

    # conductor#122: a Card the Owner moved into Build that waits on an open blocker stays in Draft. Its Stop names each
    # blocker, its column and its days there, and says when the blocker waits on the Owner.
    test "a Card held in Draft by NoBlockers is blocked, and its text names each blocker" do
      blockers = [
        %{
          card: "conductor#212",
          title: "The report",
          column: "Draft",
          since: "2026-11-28T09:00:00Z"
        },
        %{card: "harness#7", title: "The runner", column: "Build", since: "2026-11-30T13:00:00Z"},
        %{card: "dendral/guides#3", title: "The guide", column: nil, since: nil},
        %{card: "harness#9", title: "The log", column: "Review", since: nil}
      ]

      assert [{:start, %{cause: "blocked", began_at: @now, text: text}}] =
               Stops.changes(
                 nil,
                 view(stage: :draft, blockers: blockers, spec: ["no section ### Story"]),
                 @now
               )

      assert text ==
               ~s(Waits on conductor#212 "The report", in Draft for 3 days: it waits on the Owner. ) <>
                 ~s(Waits on harness#7 "The runner", in Build for 1 day. ) <>
                 ~s(Waits on dendral/guides#3 "The guide", in no column of the Board. ) <>
                 ~s(Waits on harness#9 "The log", in Review.)

      assert Stops.time_left(open("blocked", @before), @now) == 1800 - 3600
      assert Stops.words("blocked") == "waiting on a blocker"

      # The Delay's comment holds the text, so the Owner reads what the Card waits on.
      alert = Stops.alert(%{cause: "blocked", began_at: @before, text: text})
      assert alert =~ "`blocked`"

      assert alert =~
               ~s(Waits on conductor#212 "The report", in Draft for 3 days: it waits on the Owner.)

      # Zero: a Card in Draft with no open blocker is not stopped by it.
      assert cause(view(stage: :draft, blockers: []), @now) == nil
    end

    # conductor#122: a required check with no status on the newest commit is a wait on CI; once "No CI started after"
    # passes, a new Stop starts at that time, and its text names each such check.
    test "An idle Engineer whose required checks have no status is ci-running, and names them once the time passes" do
      idle = engineer("Stop", text: "Pushed.")
      over = DateTime.add(@now, 600)
      unreported = %{commit: "c0ffee1", checks: ["PR QA / test (pull_request)"], over: over}
      before_over = view(engineer: idle, unreported: unreported)

      assert [{:start, %{cause: "ci-running", began_at: @before, text: "Pushed."}}] =
               Stops.changes(nil, before_over, @now)

      open = %{cause: "ci-running", began_at: @before}
      assert Stops.changes(open, before_over, @now) == []

      assert [{:end, ^over, _by}, {:start, %{cause: "ci-running", began_at: ^over, text: text}}] =
               Stops.changes(open, before_over, DateTime.add(over, 5))

      assert text ==
               "No CI started on commit c0ffee1 in time: these required checks have no status: " <>
                 "PR QA / test (pull_request)."

      assert Stops.changes(
               %{cause: "ci-running", began_at: over},
               before_over,
               DateTime.add(over, 60)
             ) == []
    end

    # conductor#673: a required check that waits its turn in a running CI run gives no "No CI started". While a
    # required check of the commit runs, no check is timed. Else the wait runs from the later of the push and the
    # newest end of a required check.
    test "unreported/3 times no check while a required check runs, and times from the newest end of a check" do
      pushed = DateTime.to_unix(@before)
      fifteen_later = DateTime.add(@before, 15 * 60)

      running = %RequiredChecks{
        card: "conductor#1",
        commit: "c0ffee1",
        required: ["laws", "e2e"],
        reported: ["laws"],
        running: ["laws"]
      }

      assert Stops.unreported(running, pushed, 600) == nil

      # The other checks ended 2 minutes ago: e2e waits its turn, and its wait runs from that end.
      ended = DateTime.add(fifteen_later, -120)
      waits = %{running | running: [], ended_at: DateTime.to_unix(ended)}

      assert %{commit: "c0ffee1", checks: ["e2e"], over: over} =
               Stops.unreported(waits, pushed, 600)

      assert over == DateTime.add(ended, 600)
      assert DateTime.compare(fifteen_later, over) == :lt

      # No check has a status: the wait runs from the push.
      none = %{running | reported: [], running: []}

      assert %{checks: ["laws", "e2e"], over: from_push} = Stops.unreported(none, pushed, 600)
      assert from_push == DateTime.add(@before, 600)
    end

    # conductor#695: Gitea posts `pending` for a job that no runner took yet ("Waiting to run",
    # test/cassettes/gitea_pull_request_pending.json), so the job counts as started. A job that needs it has no status.
    # The Gitea Adapter reads the same statuses in test/features/conductor_695_test.exs.
    test "a required check that waits for a free runner gives no No CI started, however long it waits" do
      waits = %RequiredChecks{
        card: "conductor#1",
        commit: "c0ffee1",
        required: ["laws", "e2e"],
        reported: ["laws"],
        running: ["laws"]
      }

      assert Stops.unreported(waits, DateTime.to_unix(@before), 600) == nil

      idle = engineer("Stop", text: "Pushed.")
      walk = {RequiredChecksReported, :wait}
      card = view(engineer: idle, ci: "pending", unreported: nil, stopped_at: walk)
      day_later = DateTime.add(@before, 24 * 3600)

      assert [{:start, %{cause: "ci-running", text: "Pushed."} = stop}] =
               Stops.changes(nil, card, day_later)

      assert Stops.ender(stop) == "ci"
      assert Stops.changes(stop, card, day_later) == []
    end

    # conductor#673: with no status for any required check, 15 minutes after the push, the Stop names each check, and
    # the TechLead ends it: "A to-do item needs the TechLead".
    test "With no status for any required check past the wait, the Stop says No CI started, and the TechLead ends it" do
      idle = engineer("Stop", text: "Pushed.")
      now = DateTime.add(@before, 15 * 60)

      checks = %RequiredChecks{
        card: "conductor#1",
        commit: "c0ffee1",
        required: ["laws", "e2e"]
      }

      unreported = Stops.unreported(checks, DateTime.to_unix(@before), 600)
      open = %{cause: "ci-running", began_at: @before}

      assert [{:end, _over, _by}, {:start, %{cause: "ci-running", text: text} = item}] =
               Stops.changes(open, view(engineer: idle, unreported: unreported), now)

      assert "No CI started on commit c0ffee1" <> _rest = text
      assert text =~ "laws, e2e"
      assert Stops.ender(item) == "tech-lead"

      # A running required check gives no such Stop: it waits on CI, and CI ends it.
      running = %{checks | reported: ["laws"], running: ["laws"]}
      assert Stops.unreported(running, DateTime.to_unix(@before), 600) == nil

      walk = {RequiredChecksReported, :wait}

      assert Stops.changes(open, view(engineer: idle, unreported: nil, stopped_at: walk), now) ==
               []

      assert Stops.ender(open) == "ci"
    end

    test "One: a closed Card whose session runs is session-not-ended" do
      assert cause(view(stage: :done, engineer: engineer("Stop"), ending?: true), @now) ==
               {"session-not-ended", @now}
    end

    # conductor#542: a Card that the StateKeeper holds no Facts of, such as after a start of Conductor, is unknown. Its
    # open Stop keeps its id, whatever the Stop and the Engineer, and no Stop starts, until the Board Sensor reads it.
    test "A Card with no Facts keeps its open Stop and starts none" do
      for engineer <- [nil, engineer("Stop"), engineer("UserPromptSubmit")],
          ending? <- [false, true],
          open <- [nil | ~w(ci-failed owner-decision session-not-ended conductor-error)] do
        view = view(stage: nil, engineer: engineer, ending?: ending?)

        assert Stops.changes(open && open(open, @before), view, @now) == [],
               inspect({engineer, open})
      end
    end

    # conductor#171: a closed Card in Build or Review counts as closed too, and an Engineer with no hooks gets the
    # Stop, as Rule 1 comes before the check of the hooks.
    test "One: a closed Card not in Done whose session runs is session-not-ended, with hooks or none" do
      for stage <- [:build, :review], hook <- [nil, "Stop", "UserPromptSubmit"] do
        view = view(stage: stage, over: :closed, engineer: engineer(hook, at: nil), ending?: true)
        assert cause(view, @now) == {"session-not-ended", @now}, inspect({stage, hook})
      end

      # Zero: an open Card whose Engineer has no hooks is not stopped; a closed Card with no session is not stopped
      # either (conductor#382).
      assert cause(view(engineer: engineer(nil, at: nil)), @now) == nil
      assert cause(view(over: :closed), @now) == nil
    end

    # conductor#382: conductor#224 was closed in Build, SpecValid held it in Draft, and a `spec-invalid` Stop that
    # nothing ended sent Delays. A closed Card with no session gets no Cause from any Rule, and its open Stop ends.
    property "One: a closed Card with no session gets no Cause, in any column and any state" do
      check all(
              view <- closed_view(),
              cause <- member_of(~w(spec-invalid blocked no-reason ci-failed))
            ) do
        assert Stops.changes(nil, view, @now) == []
        assert [{:end, @now, _by}] = Stops.changes(open(cause, @before), view, @now)
      end
    end

    test "Exceptions: a failed Command of the Card is conductor-error" do
      failed = "The Command `review_code` failed after 1 try, and Oban runs it again."

      assert cause(view(conductor_error: failed, engineer: engineer("Stop")), @now) ==
               {"conductor-error", @now}
    end

    # conductor#284: the text names the Command, its tries and its last error, with no secret, and follows the error.
    test "a conductor-error Stop names its Command, its tries and its last error, and its text follows the error" do
      error =
        "** (Oban.PerformError) Conductor.Runtime.ObanUniqueJob failed with {:error, :timeout} GITEA_TOKEN=s3cr3t"

      failed =
        view(
          conductor_error:
            FailedCommands.text(%{
              command: "review_code",
              tries: 2,
              error: error,
              stopped?: false
            })
        )

      assert [{:start, %{cause: "conductor-error", text: text}}] =
               Stops.changes(nil, failed, @now)

      assert text =~ "The Command `review_code` failed after 2 tries, and Oban runs it again"
      assert text =~ "{:error, :timeout} GITEA_TOKEN=[REDACTED]"
      refute text =~ "s3cr3t"
      refute text =~ "Oban.PerformError"

      open = %{cause: "conductor-error", began_at: @before, text: text}
      assert Stops.changes(open, failed, @now) == []

      again =
        view(
          conductor_error:
            FailedCommands.text(%{command: "review_code", tries: 3, error: nil, stopped?: true})
        )

      assert [{:text, new}] = Stops.changes(open, again, @now)
      # conductor#309: the third failed try stops the Command, and the open Stop says so.
      assert new =~ "after 3 tries, and Oban runs it no more"
      assert new =~ "Oban saved no error."
      assert Stops.notices(open, [{:text, new}], @now) == Stops.notices(open, [], @now)

      assert Stops.alert(%{open | text: new}) =~ new
      refute Stops.alert(%{open | cause: "no-reason"}) =~ "review_code"
    end

    # conductor#165: the code review after the last fix try still blocks, so the Card waits for the Owner's decision,
    # not for a merge.
    # conductor#630: the review runs in Build, so a spent review stops the walk in Build, whatever the Engineer runs.
    test "a Card whose code review spent its budget is tech-lead-decision, in Build and in Review" do
      green = DateTime.add(@now, -3600)
      spent = view(stage: :build, ci: "success", green_since: green, review_spent?: true)
      assert cause(spent, @now) == {"tech-lead-decision", @now}

      assert cause(%{spent | engineer: engineer("UserPromptSubmit")}, @now) ==
               {"tech-lead-decision", @now}

      # A Card that the Owner moved to Review by hand still gives the Stop before merge-not-run.
      assert cause(%{spent | stage: :review}, @now) == {"tech-lead-decision", @now}

      # Zero: a failed review with fix tries left stops the walk at ReviewNotFailed: the Rules of the Engineer give the
      # Cause.
      assert cause(view(stage: :build, engineer: engineer("UserPromptSubmit")), @now) == nil
    end

    # conductor#794: only the Engineer ends a draft or a shortcut tag that stays, so its state gives the Cause.
    test "a wait that only the Engineer ends is tech-lead-decision only while the Engineer is idle" do
      for {stop, words} <- [
            {{NotDraft, :fail}, "Pull request #12 is still a draft"},
            {{NoShortcuts, :fail}, "Pull request #12 still has a shortcut tag"}
          ] do
        waits = fn fields ->
          view([stage: :build, ci: "success", pull: 12, stopped_at: stop] ++ fields)
        end

        # One: an idle Engineer. The text names the pull request, and quotes the Engineer.
        idle = waits.(engineer: engineer("Stop", text: "I wait."))

        assert [{:start, %{cause: "tech-lead-decision", began_at: @before, text: text}}] =
                 Stops.changes(nil, idle, @now)

        assert text =~ words
        assert text =~ "I wait."

        # An open question of the Engineer keeps its own text.
        asks = Map.put(idle, :question, "Question: go on?")
        assert [{:start, %{text: "Question: go on?"}}] = Stops.changes(nil, asks, @now)

        # Zero: the Engineer works, or waits on its own background job.
        assert cause(waits.(engineer: engineer("UserPromptSubmit")), @now) == nil
        assert cause(waits.(engineer: engineer("Stop", jobs: 1)), @now) == nil

        # No Engineer: Conductor starts one, so its delay stays an error of Conductor.
        assert cause(waits.([]), @before) == nil
        assert cause(waits.([]), @now) == {"conductor-error", @past}
        assert cause(waits.(waiting?: true), @now) == {"engineer-waiting", @now}

        # Exceptions: a turn that ended on an API error keeps the text of the error.
        failed = waits.(engineer: engineer("StopFailure", text: "rate_limit"))

        assert [{:start, %{cause: "tech-lead-decision", text: "rate_limit"}}] =
                 Stops.changes(nil, failed, @now)
      end
    end

    # conductor#630: the merge queue holds only a Card whose walk stops at MasterCurrent (conductor#548), and the Build
    # queue holds a Card that waits for an Engineer.
    test "a spent code review in Build gives way only to the Build queue, never to a merge-queue place" do
      spent = view(stage: :build, ci: "success", pull: 12, review_spent?: true)

      # Zero: no merge-queue place, and no Build queue read yet.
      assert cause(spent, @now) == {"tech-lead-decision", @now}
      assert cause(Map.put(spent, :waiting?, :unknown), @now) == {"tech-lead-decision", @now}

      # One: the head of the merge queue.
      assert cause(Map.put(spent, :queued, 0), @now) == {"tech-lead-decision", @now}

      # Many: a stale place behind other Cards in the merge queue is no merge-waiting.
      assert cause(Map.put(spent, :queued, 2), @now) == {"tech-lead-decision", @now}

      assert [{:start, %{cause: "tech-lead-decision"}}] =
               Stops.changes(nil, Map.put(spent, :queued, 2), @now)

      # Boundaries: the Build queue holds the Card, or does not.
      assert cause(Map.put(spent, :waiting?, true), @now) == {"engineer-waiting", @now}
      assert cause(Map.put(spent, :waiting?, false), @now) == {"tech-lead-decision", @now}
    end

    test "Boundaries: a green pull request in Review is merge-not-run from 10 minutes on" do
      green = DateTime.add(@now, -599)
      assert cause(view(stage: :review, ci: "success", green_since: green), @now) == nil

      green = DateTime.add(@now, -600)

      assert cause(view(stage: :review, ci: "success", green_since: green), @now) ==
               {"merge-not-run", @now}
    end

    # conductor#94: the merge budget comes from the merge history, in the view.
    test "a green pull request in Review is merge-not-run once the merge budget of the view passed" do
      green = DateTime.add(@now, -839)

      assert cause(
               view(stage: :review, ci: "success", green_since: green, merge_budget: 840),
               @now
             ) == nil

      green = DateTime.add(@now, -900)

      assert cause(
               view(stage: :review, ci: "success", green_since: green, merge_budget: 840),
               @now
             ) ==
               {"merge-not-run", DateTime.add(green, 840)}
    end

    # conductor#94: only the Owner merges an irreversible Card.
    test "an irreversible green pull request in Review is owner-decision from its green CI, never merge-not-run" do
      green = DateTime.add(@now, -3600)
      irreversible = view(stage: :review, ci: "success", green_since: green, irreversible?: true)
      assert cause(irreversible, @now) == {"owner-decision", green}
      assert cause(%{irreversible | green_since: @now}, @now) == {"owner-decision", @now}

      assert cause(%{irreversible | irreversible?: false}, @now) ==
               {"merge-not-run", DateTime.add(green, 600)}
    end

    # conductor#759: the text says why a Card with no Irreversible label waits, and names the line that ends the wait.
    test "the Stop of a Card whose Irreversible label went off says so, also when the label goes off while it is open" do
      waits =
        view(stage: :build, engineer: engineer("Stop", text: "Done."), irreversible?: true)
        |> Map.merge(%{label_off: "conductor#1", stopped_at: {Reversible, :wait}})

      said =
        "The Irreversible label went off this Card. Conductor still merges it only on the Owner's line " <>
          ~s("merge conductor#1".)

      assert [{:start, %{cause: "owner-decision", text: ^said} = stop}] =
               Stops.changes(nil, waits, @now)

      # The Stop that was open before the label went off gets the new text once.
      assert Stops.changes(%{stop | text: "Done."}, waits, @now) == [{:text, said}]
      assert Stops.changes(stop, waits, @now) == []

      # With the label on, an open Stop keeps its text.
      assert Stops.changes(%{stop | text: "Done."}, %{waits | label_off: nil}, @now) == []

      # An open dialog of the Engineer keeps its own text.
      asks = %{waits | engineer: engineer("Notification", text: "May I run it?")}

      assert [{:start, %{cause: "owner-decision", text: "May I run it?"}}] =
               Stops.changes(nil, asks, @now)
    end

    test "the merge budget is the 90th percentile of the newest 100 merges, and 10 minutes before 20" do
      assert Stops.merge_budget([]) == 600
      assert Stops.merge_budget(List.duplicate(60, 19)) == 600
      assert Stops.merge_budget(List.duplicate(600, 17) ++ [840, 1800, 1800]) == 840
      # Only the newest 100 count: 100 merges of 1 minute, then older ones of an hour.
      assert Stops.merge_budget(List.duplicate(60, 100) ++ List.duplicate(3600, 50)) == 60
      # 100 merges, 90 of them within 5 minutes: the 90th is 5 minutes.
      assert Stops.merge_budget(List.duplicate(300, 90) ++ List.duplicate(7200, 10)) == 300
      # A budget is never 0, so a merge-not-run Stop never starts at the green CI.
      assert Stops.merge_budget(List.duplicate(0, 20)) == 1
    end

    # conductor#537: each time of a merge comes from Gitea. The green time of a Card comes from its `PullRequest` Fact,
    # and the merge budget from the merges of the today `MeasureInputs` Fact, as Gitea stamped them: no time comes from
    # the Clock Fact that read them.
    test "the green time and the merge budget come from the times that Gitea stamped" do
      green = DateTime.add(@now, -900)

      cards = %{
        "conductor#1" => %{
          facts: %{
            pull_request: %PullRequest{
              card: "conductor#1",
              ci: "success",
              green_at: DateTime.to_unix(green)
            }
          }
        },
        # A Card whose CI is not green has no green time.
        "conductor#2" => %{
          facts: %{pull_request: %PullRequest{card: "conductor#2", ci: "pending"}}
        }
      }

      # 20 merges, each 14 minutes after its green CI: Gitea's times, read long after the merges.
      merges =
        for n <- 1..20,
            merged = DateTime.add(@before, -n * 3600),
            do: %{card: "c##{n}", green_at: DateTime.add(merged, -840), merged_at: merged}

      today = %MeasureInputs{
        period: "2026-12-01",
        from: @before,
        to: @now,
        merges: [],
        budget_merges: merges,
        owner_messages: []
      }

      times = PerformanceRecorder.merge_waits(cards, today)
      assert times == %{green: %{"conductor#1" => green}, merge_budget: 840}

      assert cause(
               view(stage: :review, ci: "success", green_since: green, merge_budget: 840),
               @now
             ) ==
               {"merge-not-run", DateTime.add(green, 840)}

      # A restart keeps the green time in the saved Fact, and the next read of the same merges gives the same budget.
      # Before that read the budget is unknown, never the 10 minutes of no merges.
      assert PerformanceRecorder.merge_waits(cards, today) == times
      assert PerformanceRecorder.merge_waits(cards, nil) == %{times | merge_budget: :unknown}
    end

    # conductor#537: an unknown merge budget, before the Measures Sensor reads Gitea after a restart, starts no Stop,
    # also long past each budget. It keeps an open merge-not-run Stop. Each other open Stop ends: the Card waits on its
    # merge.
    test "An unknown merge budget starts no merge-not-run Stop and keeps the open one" do
      green = DateTime.add(@now, -7200)
      view = view(stage: :review, ci: "success", green_since: green, merge_budget: :unknown)

      assert Stops.changes(nil, view, @now) == []
      assert Stops.changes(open("merge-not-run", DateTime.add(green, 840)), view, @now) == []

      assert [{:end, @now, _by}] =
               Stops.changes(open("conductor-error", DateTime.add(green, 60)), view, @now)
    end

    test "A working Engineer is not stopped, from the time of its prompt" do
      assert cause(view(engineer: engineer("UserPromptSubmit")), @now) == nil
      assert cause(view(engineer: engineer("PostToolUse")), @now) == nil
    end

    test "An Engineer on a dialog is owner-decision" do
      assert cause(view(engineer: engineer("Notification")), @now) == {"owner-decision", @before}
      assert cause(view(engineer: engineer("PreToolUse")), @now) == {"owner-decision", @before}
    end

    # conductor#94: the text rule `asks?/1` went; the real dialog (conductor#121) tells when an Engineer asks.
    test "An idle Engineer's words do not count: a question or a menu gets the Cause of what the Card waits on" do
      for text <- [
            "Which one do you want?\n",
            "Two ways to fix it:\n\n1) One sobelow_skip.\n2) No skip.",
            "Pick one: 1) A 2) B",
            "Done:\n\n1. The Rules.\n2. The table.",
            "See http://gitea/pulls?state=open for the list."
          ] do
        idle = engineer("Stop", text: text)
        assert cause(view(engineer: idle), @now) == {"conductor-error", @past}, text
        assert cause(view(engineer: idle, ci: "pending"), @now) == {"ci-running", @before}, text
      end
    end

    test "An idle Engineer waits on CI: ci-running, then ci-failed" do
      idle = engineer("Stop", text: "Pushed.")
      assert cause(view(engineer: idle, ci: "pending"), @now) == {"ci-running", @before}
      assert cause(view(engineer: idle, ci: "failure"), @now) == {"ci-failed", @before}
      assert cause(view(engineer: idle, ci: "error"), @now) == {"ci-failed", @before}
    end

    # conductor#674: each failed job of the newest commit names an Owner step, so only the Owner clears the red CI.
    test "A red CI whose failed jobs each name an Owner step is owner-decision, whose text names the step" do
      step = "OWNER STEP: make review-writes REPO=Dendral-Platform PR=954"
      idle = engineer("Stop", text: "Pushed.")

      for engineer <- [idle, nil], ci <- ["failure", "error"] do
        view = view(engineer: engineer, ci: ci, pull: 954, owner_step: step)

        assert [{:start, %{cause: "owner-decision", text: ^step}}] =
                 Stops.changes(nil, view, @now)
      end

      # Each Stop names the one Actor who ends it: the Owner, who sees it on the Owner's to-do list.
      assert Stops.ender(%{cause: "owner-decision", text: step}) == "owner"

      # A red job with no Owner step waits on the Engineer, as before.
      assert cause(view(engineer: idle, ci: "failure", owner_step: nil), @now) ==
               {"ci-failed", @before}

      # So does a red job with no Owner step next to one that names it (conductor#737).
      jobs = [%{name: "PR rules", owner_step: step}, %{name: "PR QA / test", owner_step: nil}]
      red = PullRequest.with_failed_jobs(%PullRequest{card: "conductor#1", ci: "failure"}, jobs)

      assert cause(view(engineer: idle, ci: "failure", owner_step: red.owner_step), @now) ==
               {"ci-failed", @before}

      # Green CI on the newest commit ends the Stop.
      open = %{cause: "owner-decision", began_at: @before, text: step}
      green = view(engineer: idle, ci: "success", pull: 954)
      assert [{:end, _at, _by} | _starts] = Stops.changes(open, green, @now)
    end

    # conductor#160: the Card's branch has an open pull request that Gitea does not link to the Card.
    test "An idle Engineer of a Card in Build with an unlinked pull request is pull-request-unlinked" do
      unlinked = %{card: "conductor#160", pull: 182}
      idle = engineer("Stop", text: "PR open.")

      assert [{:start, %{cause: "pull-request-unlinked", began_at: @before, text: text}}] =
               Stops.changes(nil, view(engineer: idle, unlinked: unlinked), @now)

      assert text =~ "pull request #182"
      assert text =~ "`Closes #160`"
    end

    test "An unlinked pull request is no Stop while the Engineer works or asks, or outside Build" do
      unlinked = %{card: "conductor#160", pull: 182}

      assert cause(view(engineer: engineer("PostToolUse"), unlinked: unlinked), @now) == nil

      assert cause(view(engineer: engineer("Notification"), unlinked: unlinked), @now) ==
               {"owner-decision", @before}

      assert cause(view(engineer: engineer("Stop", text: "Shall I?"), unlinked: unlinked), @now) ==
               {"pull-request-unlinked", @before}

      assert cause(view(stage: :review, engineer: engineer("Stop"), unlinked: unlinked), @now) ==
               {"conductor-error", @past}
    end

    test "Simple: an idle Engineer that no Rule matches waits on Conductor, then is conductor-error (conductor#492)" do
      assert cause(view(engineer: engineer("Stop", text: "Done.")), @now) ==
               {"conductor-error", @past}

      assert cause(view(engineer: engineer("SessionEnd")), @now) == {"conductor-error", @past}
      assert cause(view(ci: "success"), @now) == {"conductor-error", @past}
    end

    # conductor#359: a Card in Build that the Build queue holds waits its turn for an Engineer. The Cause has no budget,
    # so it never becomes a Delay. A Card in Build with no Engineer that the queue does not hold waits on Conductor:
    # conductor-error (conductor#492).
    test "A Card in Build that the Build queue holds is engineer-waiting, with no budget" do
      assert cause(view(waiting?: true), @now) == {"engineer-waiting", @now}

      assert cause(view(waiting?: true, ci: "failure", pull: 12), @now) ==
               {"engineer-waiting", @now}

      assert Stops.words("engineer-waiting") == "waiting for an Engineer"
      assert Stops.time_left(open("engineer-waiting", @before), @now) == nil
      assert Stops.notices(open("engineer-waiting", @before), [], @now) == [:shown]

      assert cause(view(waiting?: false), @now) == {"conductor-error", @past}
      assert cause(view([]), @now) == {"conductor-error", @past}
      assert cause(view(stage: :review, waiting?: true), @now) == {"conductor-error", @past}
    end

    # conductor#654: the Build queue names a Card whose Engineer keeps dying soon after its start. Conductor starts
    # it no more, so its Stop asks the TechLead, before the start budget of its newest start.
    test "A Card in Build whose Engineer keeps dying is engineer-keeps-dying, and the TechLead ends it" do
      started = view(dying?: true, started: DateTime.add(@now, -60))
      assert cause(started, @now) == {"engineer-keeps-dying", @now}
      assert Stops.words("engineer-keeps-dying") == "Engineer keeps dying"
      assert Stops.ender(%{cause: "engineer-keeps-dying"}) == "tech-lead"
      assert Stops.needs_action?(%{cause: "engineer-keeps-dying"})

      # A running Engineer, or a Card that the Build queue does not name, gets no such Stop.
      refute match?({"engineer-keeps-dying", _since}, cause(view(dying?: false), @now))
    end

    # conductor#548: a green branch behind master with Cards ahead of it in the merge queue of its repo waits its turn.
    # Its text names its place and changes with it, and the Cause has no budget, so it never becomes a Delay. The head
    # of an order that no Card holds has none ahead: it waits on Conductor's update.
    test "A green Card in Build with Cards ahead in the merge queue is merge-waiting, with its place and no budget" do
      queued =
        view(
          ci: "success",
          pull: 12,
          queued: 2,
          stopped_at: {MasterCurrent, :wait},
          engineer: engineer("Stop", text: "Done.")
        )

      assert cause(queued, @now) == {"merge-waiting", @before}
      assert cause(%{queued | engineer: nil}, @now) == {"merge-waiting", @now}

      assert [{:start, %{cause: "merge-waiting", text: "2 ahead in the queue"}}] =
               Stops.changes(nil, queued, @now)

      assert Stops.changes(
               Map.put(open("merge-waiting", @before), :text, "3 ahead in the queue"),
               queued,
               @now
             ) ==
               [{:text, "2 ahead in the queue"}]

      assert Stops.changes(
               Map.put(open("merge-waiting", @before), :text, "2 ahead in the queue"),
               queued,
               @now
             ) == []

      assert Stops.words("merge-waiting") == "waiting to merge"
      assert Stops.pill("merge-waiting") == {"Queued", :machine}
      assert Stops.time_left(open("merge-waiting", @before), @now) == nil
      assert Known.ender("merge-waiting", false) == "build-queue"
      refute Stops.needs_action?(%{cause: "merge-waiting", text: "2 ahead in the queue"})

      # A walk at MasterCurrent that the newest merge queue does not hold has an unknown place (conductor#600); a walk
      # that no Check stops waits on Conductor's next Command.
      assert cause(%{queued | queued: nil}, @now) == nil

      assert cause(%{queued | queued: nil, stopped_at: nil}, @now) ==
               {"conductor-error", @past}

      assert cause(%{queued | stage: :review}, @now) != {"merge-waiting", @before}

      # conductor#630: the merge queue holds only a Card whose walk stops at MasterCurrent, so a stale place of a Card
      # whose walk stops before it names no turn.
      assert cause(%{queued | stopped_at: {CodeReviewPassed, :fail}}, @now) ==
               {"tech-lead-decision", @now}

      assert cause(%{queued | stopped_at: {CodeReviewPassed, :wait}}, @now) !=
               {"merge-waiting", @before}
    end

    # conductor#121 (the bug of conductor#173): only a person moves such a Card on, whatever the Engineer's words.
    test "An idle Engineer of a Card in Build with no pull request and no CI is tech-lead-decision" do
      blocked = "I'm blocked on this Card. A person must change AGENTS.md."

      for text <- [blocked, "Done.", nil] do
        idle = engineer("Stop", text: text)

        assert [{:start, %{cause: "tech-lead-decision", began_at: @before, text: ^text}}] =
                 Stops.changes(nil, view(engineer: idle, pull: nil), @now)
      end
    end

    # conductor#542, conductor#600: the Engineer may have opened a pull request since the GitHost Sensor's newest read
    # of the Card. The Card waits on no Owner's decision until the next read, and an open Stop stays.
    test "An idle Engineer whose pull request no read names yet is not owner-decision" do
      view = view(engineer: engineer("Stop"), pull: nil, unread?: true)
      assert Stops.changes(nil, view, @now) == []
      assert Stops.changes(open("owner-decision", @before), view, @now) == []
      assert Stops.changes(open("ci-running", @before), view, @now) == []

      # An Engineer on a dialog waits on the Owner by its newest hook, which is no old Fact.
      asking = view(engineer: engineer("Notification"), pull: nil, unread?: true)
      assert cause(asking, @now) == {"owner-decision", @before}
    end

    # conductor#600: a Card that the StateKeeper did not read since its newest write starts no Stop from its old Facts:
    # the red CI of the old commit, the green CI of the old review, or the old pull request.
    # conductor#600: Known reads the Cause of each Card's Fact as unknown while the Card is unread, whatever the
    # Stage, the merge that Conductor ran, the Build queue and the required checks.
    test "Known gives :unknown for each Cause of the Card's Facts while the Card is unread" do
      for cause <-
            ~w(ci-running ci-failed merge-not-run owner-decision pull-request-unlinked no-reason),
          stage <- [:build, :review],
          merged <- [false, true],
          waiting <- [true, false, :unknown],
          unreported <- [nil, :unknown] do
        view = %{
          stage: stage,
          merged?: merged,
          unread?: true,
          waiting?: waiting,
          unreported: unreported
        }

        assert Known.cause(cause, view) == :unknown, inspect({cause, view})
      end

      # A green Card behind master that the newest merge queue does not hold has an unknown place.
      behind = {MasterCurrent, :fail}

      assert Known.cause("no-reason", %{stage: :build, stopped_at: behind, queued: nil}) ==
               :unknown

      assert Known.cause("no-reason", %{stage: :build, stopped_at: behind, queued: 0}) ==
               "no-reason"
    end

    # conductor#630: the merge queue holds only a Card whose walk stops at MasterCurrent (conductor#548).
    test "Known.place/1 gives a merge-queue place only to a walk that stops at MasterCurrent" do
      behind = {MasterCurrent, :fail}

      # Zero: no place, and no read of the merge queue.
      assert Known.place(%{stopped_at: behind, queued: nil}) == nil
      assert Known.place(%{stopped_at: behind}) == nil

      # One: the head of the order.
      assert Known.place(%{stopped_at: behind, queued: 0}) == 0

      # Many: Cards ahead of it.
      assert Known.place(%{stopped_at: behind, queued: 3}) == 3

      # Boundaries: a walk that stops before MasterCurrent, or at no Check, has no place.
      for stopped_at <- [
            {CodeReviewPassed, :fail},
            {CodeReviewPassed, :wait},
            {CIGreen, :fail},
            nil
          ],
          do:
            assert(Known.place(%{stopped_at: stopped_at, queued: 2}) == nil, inspect(stopped_at))
    end

    # conductor#600: one rule for every unread Fact replaces the special case of conductor#542.
    test "no code names unread_pull" do
      for file <- Path.wildcard("lib/**/*.ex"),
          do: refute(File.read!(file) =~ "unread_pull", file)
    end

    test "An unread Card starts no Stop from its Facts, and keeps its open Stop" do
      idle = engineer("Stop")

      for view <- [
            view(engineer: idle, pull: 12, ci: "failure", unread?: true),
            view(engineer: idle, pull: 12, ci: "pending", unread?: true),
            view(engineer: idle, unlinked: %{card: "c#1", pull: 9}, unread?: true),
            view(
              stage: :review,
              ci: "success",
              green_since: DateTime.add(@now, -3600),
              unread?: true
            )
          ] do
        assert Stops.changes(nil, view, @now) == []
        assert Stops.changes(open("ci-failed", @before), view, @now) == []
      end

      # The next read gives the true Stop.
      assert cause(view(engineer: idle, pull: 12, ci: "failure", unread?: false), @now) ==
               {"ci-failed", @before}
    end

    test "Boundaries: a pull request, CI, Review or no session keeps the earlier Causes" do
      idle = engineer("Stop", text: "Done.")

      # A pull request whose newest commit has no CI status waits on CI (conductor#496).
      assert cause(view(engineer: idle, pull: 12), @now) == {"ci-running", @before}

      assert cause(view(engineer: idle, pull: nil, ci: "pending"), @now) ==
               {"ci-running", @before}

      assert cause(view(engineer: idle, pull: nil, ci: "failure"), @now) == {"ci-failed", @before}

      assert cause(view(engineer: idle, pull: nil, ci: "success"), @now) ==
               {"conductor-error", @past}

      assert cause(view(stage: :review, engineer: idle, pull: nil), @now) ==
               {"conductor-error", @past}

      # A Card with no session has no idle Engineer: Conductor must start one.
      assert cause(view(pull: nil), @now) == {"conductor-error", @past}
      # A working Engineer is no Stop.
      assert cause(view(engineer: engineer("UserPromptSubmit"), pull: nil), @now) == nil
    end

    test "Interfaces: an Engineer with no state line yet (no hooks) is not stopped" do
      assert cause(view(engineer: engineer(nil, at: nil)), @now) == nil
    end
  end

  # conductor#491: a Command that Conductor ran is a Fact at once, and a Fact that the StateKeeper did not read is
  # unknown. Before it, Dendral-Platform#863 got merge-not-run one second after its merge, and each Card got
  # session-not-ended before its stop_engineer ran, and no-reason before the first Build queue after a deploy.
  describe "the finished Commands and the unknown Facts (conductor#491)" do
    @green ~U[2026-12-01 13:50:00Z]

    test "a merge that Conductor ran gives no merge-not-run, and ends the open one" do
      green = view(stage: :review, ci: "success", green_since: @green)
      assert cause(green, @now) == {"merge-not-run", DateTime.add(@green, 600)}

      merged = Map.put(green, :merged?, true)
      assert cause(merged, @now) == nil

      assert [{:end, @now, "card-changed"}] =
               Stops.changes(open("merge-not-run", @before), merged, @now)

      # Zero: a merged Card in Review gets no owner-decision and no no-reason either; a guard refusal stays.
      assert cause(Map.put(merged, :stopped_at, {CodeReviewPassed, :fail}), @now) == nil
      assert cause(Map.put(merged, :green_since, nil), @now) == nil
      failed = Map.put(merged, :conductor_error, "The Command `merge_pull_request` failed.")
      assert cause(failed, @now) == {"conductor-error", @now}
    end

    test "a closed Card gets session-not-ended only once its stop_engineer is done" do
      closed = view(stage: :done, engineer: engineer("Stop"))

      assert cause(closed, @now) == nil
      assert cause(Map.put(closed, :ending?, false), @now) == nil
      assert cause(Map.put(closed, :ending?, true), @now) == {"session-not-ended", @now}

      # An open Stop of the Card before its work was over ends: Conductor ends the session.
      assert [{:end, @now, "card-closed"}] =
               Stops.changes(open("ci-running", @before), closed, @now)
    end

    test "an unread Build queue gives no no-reason, and keeps the open Stop" do
      unread = view(waiting?: :unknown)

      assert cause(unread, @now) == nil
      assert Stops.changes(open("engineer-waiting", @before), unread, @now) == []
      assert Stops.changes(open("no-reason", @before), unread, @now) == []

      # An idle Engineer whose Card would be no-reason waits for the first queue too.
      assert cause(
               view(waiting?: :unknown, engineer: engineer("Stop"), pull: 12, ci: "success"),
               @now
             ) == nil

      # The queue is read: the Rules give their Cause again.
      assert cause(view(waiting?: false), @now) == {"conductor-error", @past}
      assert cause(view(waiting?: true), @now) == {"engineer-waiting", @now}
    end

    test "required checks of an older commit give no no-reason, and keep the open Stop" do
      idle = engineer("Stop", text: "Updated the branch.")
      stale = view(engineer: idle, pull: 12, ci: "success", unreported: :unknown)

      assert cause(stale, @now) == nil
      assert Stops.changes(open("ci-running", @before), stale, @now) == []
    end

    test "an unknown Fact hides no Cause that the Rules know" do
      idle = engineer("Stop")

      assert cause(view(waiting?: :unknown, ci: "failure", pull: 12), @now) == {"ci-failed", @now}

      assert cause(view(unreported: :unknown, engineer: idle, ci: "pending"), @now) ==
               {"ci-running", @before}

      assert cause(view(unreported: :unknown, engineer: engineer("UserPromptSubmit")), @now) ==
               nil

      assert cause(view(unreported: :unknown, engineer: engineer("Notification")), @now) ==
               {"owner-decision", @before}
    end
  end

  # conductor#472: between the move out of the Build queue and the first hook of the session, the Card has no Engineer
  # state. It fell to `no-reason`, so a starting Engineer gave a false item on the TechLead's to-do list.
  # conductor#533: `started` is the insert time of the start job that Oban completed, so a restart keeps the budget.
  describe "a starting Engineer (conductor#472)" do
    test "Scenario: the queue releases a Card, and no hook has come yet: the Card has no Stop" do
      started = DateTime.add(@now, -5)

      assert cause(view(started: started), @now) == nil
      assert cause(view(started: started, engineer: engineer(nil, at: nil)), @now) == nil
      assert cause(view(started: started, ci: "success", pull: 12), @now) == nil
    end

    test "Scenario: the Engineer never sends a hook: the Card has the Stop engineer-not-started" do
      started = DateTime.add(@now, -600)
      over = DateTime.add(started, 300)

      assert cause(view(started: started), @now) == {"engineer-not-started", over}

      assert cause(view(started: started, engineer: engineer(nil, at: nil)), @now) ==
               {"engineer-not-started", over}

      assert Stops.words("engineer-not-started") == "Engineer did not start"
      assert Stops.time_left(open("engineer-not-started", over), @now) == 600 - 300
      assert Stops.needs_action?(%{cause: "engineer-not-started"})
      assert Stops.alert(open("engineer-not-started", over)) =~ "The TechLead must act"
    end

    test "Boundaries: the first hook, another Stage, or no start keeps the other Rules" do
      started = DateTime.add(@now, -600)

      assert cause(view(started: started, engineer: engineer("UserPromptSubmit")), @now) == nil

      assert cause(view(started: started, engineer: engineer("Stop"), pull: nil), @now) ==
               {"tech-lead-decision", @before}

      assert cause(view(started: started, conductor_error: "The Command failed."), @now) ==
               {"conductor-error", @now}

      assert cause(view(stage: :review, started: started), @now) == {"conductor-error", @past}
      assert cause(view(started: nil), @now) == {"conductor-error", @past}

      # The start budget ends at its last second: the Stop starts there.
      assert cause(view(started: DateTime.add(@now, -299)), @now) == nil

      assert cause(view(started: DateTime.add(@now, -300)), @now) ==
               {"engineer-not-started", @now}
    end

    test "the first hook ends the Stop, and names its sender" do
      started = DateTime.add(@now, -600)
      open = open("engineer-not-started", DateTime.add(started, 300))
      working = engineer("UserPromptSubmit", at: @now, from: "tech-lead")

      assert Stops.changes(open, view(started: started, engineer: working), @now) ==
               [{:end, @now, "tech-lead"}]
    end

    # The check of the class (the Card's Root Cause): no Card view whose Engineer started within the start budget, and
    # sent no hook yet, gives `no-reason`, whatever else the view holds.
    property "no view of a Card in Build whose Engineer started within the start budget gives no-reason" do
      check all(
              state <- later_state(),
              engineer <- member_of([nil, engineer(nil, at: nil)]),
              ago <- integer(0..299)
            ) do
        view =
          view(
            [stage: :build, engineer: engineer, started: DateTime.add(@now, -ago)] ++
              Map.to_list(state)
          )

        refute match?({"no-reason", _since}, cause(view, @now))
        refute match?({"engineer-not-started", _since}, cause(view, @now))
      end
    end
  end

  # conductor#446: who ends the Cause of an item decides whether it makes Conductor type the TechLead's to-do list.
  # conductor#516: each Cause names who ends it.
  describe "Known.ender/2" do
    test "no Stop names no ender; CI ends ci-running only within its wait" do
      assert Known.ender(nil, true) == nil
      assert Known.ender("ci-running", false) == "ci"
      assert Known.ender("ci-running", true) == "tech-lead"
      assert Known.ender("engineer-waiting", true) == "build-queue"
      assert Known.ender("merge-not-run", false) == "tech-lead"
    end

    # conductor#695: "Only the Actor who ends a Stop hears of it". Only the blocker moves a blocked Card on, also a
    # blocker that waits on the Owner; the TechLead acts for a blocker in no column of the Board.
    test "the Owner never ends a blocked Stop, whatever its text" do
      in_draft = ~s(Waits on conductor#9 "B", in Draft for 1 day: it waits on the Owner.)
      in_review = ~s(Waits on conductor#9 "B", in Review for 1 day.)
      off_board = ~s(Waits on conductor#9 "B", in no column of the Board.)
      # A title that holds the words of a blocker off the Board says nothing of its column.
      title = ~s(Waits on conductor#9 "A Card, in no column of the Board.", in Review.)

      for {text, ender} <- [
            {nil, "blocker"},
            {"", "blocker"},
            {in_draft, "blocker"},
            {in_review, "blocker"},
            {title, "blocker"},
            {off_board, "tech-lead"},
            {in_draft <> " " <> off_board, "tech-lead"}
          ] do
        stop = Map.put(open("blocked", @now), :text, text)
        assert Stops.ender(stop) == ender, inspect(text)
        assert Stops.needs_action?(stop) == (ender == "tech-lead"), inspect(text)
        refute Stops.alert(stop) =~ "The Owner must act.", inspect(text)
      end

      for stalled? <- [true, false], do: assert(Known.ender("blocked", stalled?) != "owner")
    end
  end

  # conductor#564: an Engineer whose session lost its Claude login stops its Card with `logged-out`. Conductor writes
  # the login and restarts the Engineer once; a login that fails again after that restart waits on the TechLead.
  describe "a lost login (conductor#564)" do
    @failed ~U[2026-12-01 13:30:00Z]

    defp logged_out,
      do: engineer("StopFailure", logged_out: true, at: @failed, text: "Failed to authenticate.")

    defp restarted(at),
      do: %{command: "restart_engineer", at: at}

    test "a logged-out Engineer stops its Card in Build or Review from its StopFailure, with the pill Logged out" do
      for stage <- [:build, :review] do
        assert [{:start, %{cause: "logged-out", began_at: @failed, text: text}}] =
                 Stops.changes(nil, view(stage: stage, engineer: logged_out()), @now)

        assert text =~ "Conductor writes the login again and restarts the Engineer once"
        assert text =~ "Failed to authenticate."
      end

      assert Stops.words("logged-out") == "logged out"
      assert Stops.pill("logged-out") == {"Logged out", :broke}
    end

    test "Conductor ends the first Stop: it needs no action of the TechLead" do
      [{:start, stop}] = Stops.changes(nil, view(engineer: logged_out()), @now)
      assert Known.ender("logged-out", false) == "conductor"
      refute Stops.needs_action?(stop)
    end

    test "a login that fails again after Conductor's restart waits on the TechLead" do
      view = view(engineer: logged_out(), acted: restarted(~U[2026-12-01 13:20:00Z]))
      [{:start, stop}] = Stops.changes(nil, view, @now)

      assert stop.text =~ "failed again after Conductor restarted the Engineer"
      assert Known.ender("logged-out", true) == "tech-lead"
      assert Stops.needs_action?(stop)
    end

    test "a restart that Conductor queues or runs keeps the Stop open" do
      open = %{cause: "logged-out", began_at: @failed}
      acting = %{command: "restart_engineer", since: ~U[2026-12-01 13:32:00Z]}
      assert Stops.changes(open, view(engineer: logged_out(), acting: acting), @now) == []
    end

    test "the next prompt ends the Stop, ended by its sender" do
      open = %{cause: "logged-out", began_at: @failed}
      working = engineer("UserPromptSubmit", from: "conductor", at: ~U[2026-12-01 13:40:00Z])

      assert [{:end, ~U[2026-12-01 13:40:00Z], "conductor"}] =
               Stops.changes(open, view(engineer: working), @now)
    end

    test "Boundaries: a Card in Draft or whose work is over gets no logged-out Stop" do
      assert Stops.changes(nil, view(stage: :draft, engineer: logged_out()), @now) == []

      assert [{:start, %{cause: "session-not-ended"}}] =
               Stops.changes(nil, view(stage: :done, engineer: logged_out(), ending?: true), @now)
    end
  end

  # conductor#746, the rule "A turn that ends on an API error is a Stop that the TechLead ends"
  # (guides/architecture/card-lifecycle.md, "Stop Causes").
  describe "a turn that ended on an API error (conductor#746)" do
    @error_text "The turn ended on the error rate_limit. API Error: 429"

    defp api_error(fields \\ []),
      do: engineer("StopFailure", [at: @failed, text: @error_text] ++ fields)

    test "the Card in Build waits on the TechLead from the hook, whatever else it waits on" do
      for fields <- [
            [pull: nil],
            [pull: 7, ci: "pending"],
            [pull: 7, ci: "failure"],
            [pull: 7, ci: "success"],
            [pull: nil, question: "Question: which name?"],
            [pull: 7, ci: "success", queued: 2, stopped_at: {MasterCurrent, :fail}],
            [pull: 7, ci: "success", review_spent?: true]
          ] do
        view = view([engineer: api_error()] ++ fields)

        assert [
                 {:start,
                  %{cause: "tech-lead-decision", began_at: @failed, text: @error_text} = stop}
               ] = Stops.changes(nil, view, @now),
               inspect(fields)

        assert Stops.ender(stop) == "tech-lead"
        assert Stops.needs_action?(stop)
      end
    end

    test "a background job that still runs does not hide it" do
      assert cause(view(engineer: api_error(jobs: 1), pull: nil), @now) ==
               {"tech-lead-decision", @failed}
    end

    test "the next prompt ends the Stop, ended by its sender" do
      open = open("tech-lead-decision", @failed)
      prompted = ~U[2026-12-01 13:40:00Z]
      working = engineer("UserPromptSubmit", from: "tech-lead", at: prompted)

      assert Stops.changes(open, view(engineer: working, pull: nil), @now) ==
               [{:end, prompted, "tech-lead"}]
    end

    test "Boundaries: a lost login, a Card in Draft, a Card whose work is over and a Command in flight keep their Rule" do
      assert {"logged-out", @failed} = cause(view(engineer: api_error(logged_out: true)), @now)
      assert Stops.changes(nil, view(stage: :draft, engineer: api_error()), @now) == []

      assert [{:start, %{cause: "session-not-ended"}}] =
               Stops.changes(nil, view(stage: :done, engineer: api_error(), ending?: true), @now)

      acting = %{command: "notify_engineer", since: ~U[2026-12-01 13:55:00Z]}
      assert Stops.changes(nil, view(engineer: api_error(), acting: acting), @now) == []
    end
  end

  describe "needs_action?/1" do
    test "a quiet Cause needs no action of the TechLead" do
      refute Stops.needs_action?(%{cause: "ci-running", text: "Pushed."})
      refute Stops.needs_action?(%{cause: "engineer-waiting", text: nil})
    end

    # conductor#516: no CI ends a wait past "No CI started after", so the TechLead must act.
    test "a ci-running Stop past No CI started after needs action" do
      assert Stops.needs_action?(%{
               cause: "ci-running",
               text:
                 "No CI started on commit c0ffee1 in time: these required checks have no status: ci."
             })
    end

    test "each Cause that the TechLead ends, and an item that is no Stop, needs action" do
      for cause <-
            ~w(tech-lead-decision guard-refused spec-invalid pull-request-unlinked ci-failed
                      merge-not-run session-not-ended conductor-error no-reason deploy-failed),
          do: assert(Stops.needs_action?(%{cause: cause}), cause)
    end

    # conductor#650: the Owner hears of a Stop that the Owner ends as a Delay, and a blocked Card follows its blocker's
    # own Stop, so one blocker gives one item.
    test "a Stop that the Owner or the blocker ends never needs the TechLead to act" do
      for cause <- ~w(owner-decision not-acknowledged blocked),
          delayed_at <- [nil, @now],
          do: refute(Stops.needs_action?(%{cause: cause, delayed_at: delayed_at}), cause)
    end

    # conductor#650: a machine that did not end its wait within the time budget needs the TechLead.
    test "a machine's Stop needs action once it passed its time budget" do
      for cause <- ~w(ci-running engineer-waiting logged-out) do
        refute Stops.needs_action?(%{cause: cause, delayed_at: nil, time_left: 60}), cause
        assert Stops.needs_action?(%{cause: cause, delayed_at: @now}), cause
        assert Stops.needs_action?(%{cause: cause, delayed_at: nil, time_left: 0}), cause
      end
    end
  end

  describe "changes/3" do
    test "Zero: no open Stop and no Cause changes nothing" do
      assert Stops.changes(nil, view(engineer: engineer("UserPromptSubmit")), @now) == []
    end

    # A Stop holds no engineer and no last_hook: no code reads them (conductor#528).
    test "One: a new Cause starts a Stop with the Engineer's last message, and no engineer and no last hook" do
      idle = engineer("Stop", text: "Done.")

      assert Stops.changes(nil, view(engineer: idle, ci: "pending"), @now) == [
               {:start, %{cause: "ci-running", began_at: @before, text: "Done."}}
             ]
    end

    test "A Cause with no time of its own starts now" do
      assert [{:start, %{cause: "session-not-ended", began_at: @now}}] =
               Stops.changes(
                 nil,
                 view(stage: :done, engineer: engineer("Stop"), ending?: true),
                 @now
               )
    end

    test "The same Cause from the same time changes nothing" do
      idle = engineer("Stop", text: "Done.")

      assert Stops.changes(open("ci-running", @before), view(engineer: idle, ci: "pending"), @now) ==
               []
    end

    test "A prompt ends the Stop at its time, by its sender" do
      for {from, by} <- [
            {"owner", "owner"},
            {"tech-lead", "tech-lead"},
            {"conductor", "conductor"}
          ] do
        working = engineer("UserPromptSubmit", at: @now, from: from)

        assert Stops.changes(open("owner-decision", @before), view(engineer: working), @now) ==
                 [{:end, @now, by}]
      end
    end

    # conductor#524: Claude Code starts a turn at the end of a background job, with a prompt that no person typed.
    test "An Engineer that wakes up at the end of its background job ends the Stop by the Engineer, not by the Owner" do
      input =
        "test/fixtures/hooks/wake_up.json"
        |> File.read!()
        |> Jason.decode!()
        |> Map.fetch!("input")

      woke =
        EngineerState.next(
          engineer("Stop", text: "Tests run."),
          %EngineerHook{
            session: "conductor#1",
            hook: input["hook_event_name"],
            at: @now,
            from: EngineerState.from(input["hook_event_name"], input)
          }
        )

      for cause <- ["owner-decision", "tech-lead-decision"] do
        assert Stops.changes(open(cause, @before), view(engineer: woke), @now) ==
                 [{:end, @now, "engineer"}]
      end
    end

    # conductor#747: a wait on CI belongs to one push. A turn of the Engineer or a Command does not end it.
    test "A ci-running Stop stays over a turn of the Engineer and a Command, with or without a known push" do
      open = open("ci-running", @before)
      works = engineer("UserPromptSubmit", at: @now, from: "tech-lead")
      idle = engineer("Stop", at: @now, text: "Answered.")
      acting = %{command: "notify_engineer", since: @now}

      # The push at the second of the start of the Stop is the push that the Stop waits on.
      for pushed <- [nil, DateTime.add(@before, -10), @before],
          fields <- [[engineer: works], [engineer: idle], [engineer: idle, acting: acting], []] do
        card = view([ci: "pending", pull: 12, pushed_at: pushed] ++ fields)
        assert Stops.changes(open, card, @now) == [], inspect({pushed, fields})
      end

      # A Command that hangs, a dialog, an API error and a move back to Draft end it, as before.
      hangs = view(ci: "pending", acting: %{command: "notify_engineer", since: @before})

      assert [{:end, @past, "ci"}, {:start, %{cause: "conductor-error"}}] =
               Stops.changes(open, hangs, @now)

      asks = view(ci: "pending", engineer: engineer("Notification", at: @now))

      assert [{:end, @now, "ci"}, {:start, %{cause: "owner-decision"}}] =
               Stops.changes(open, asks, @now)

      failed = view(ci: "pending", engineer: engineer("StopFailure", at: @now))

      assert [{:end, @now, "ci"}, {:start, %{cause: "tech-lead-decision"}}] =
               Stops.changes(open, failed, @now)

      assert Stops.changes(open, view(stage: :draft, stopped_at: {CIEnded, :wait}), @now) ==
               [{:end, @now, "ci"}]
    end

    test "A newer push ends a ci-running Stop at the push, and the wait on the new CI starts then or at the turn's end" do
      open = open("ci-running", @before)
      pushed = DateTime.add(@before, 600)
      card = &view(ci: "pending", pull: 12, pushed_at: pushed, engineer: &1)

      # The Engineer still works: the wait starts at the end of its turn.
      works = engineer("PostToolUse", at: DateTime.add(@before, 300))
      assert Stops.changes(open, card.(works), @now) == [{:end, pushed, "ci"}]

      ended = DateTime.add(@before, 660)
      idle = engineer("Stop", at: ended)

      assert [{:end, ^pushed, "ci"}, {:start, %{cause: "ci-running", began_at: ^ended}}] =
               Stops.changes(open, card.(idle), @now)

      # Conductor's update_branch pushes while the Engineer is idle, or while none runs.
      for engineer <- [engineer("Stop"), nil] do
        assert [{:end, ^pushed, "ci"}, {:start, %{cause: "ci-running", began_at: ^pushed} = next}] =
                 Stops.changes(open, card.(engineer), @now)

        # The same push ends no second Stop.
        assert Stops.changes(next, card.(engineer), @now) == []
        assert Stops.changes(next, card.(works), @now) == []
      end

      # A push after the Engineer's turn and before the first Clock Fact starts the wait.
      assert [{:start, %{cause: "ci-running", began_at: ^pushed}}] =
               Stops.changes(nil, card.(engineer("Stop")), @now)

      # The clock of the Git host is ahead: the push counts once Conductor's clock reaches it.
      early = DateTime.add(pushed, -1)
      assert Stops.changes(open, card.(engineer("Stop")), early) == []

      assert [{:end, ^pushed, "ci"}, {:start, _stop}] =
               Stops.changes(open, card.(engineer("Stop")), pushed)
    end

    test "CI ends a ci-running Stop at its end, also after or in a later turn of the Engineer" do
      open = open("ci-running", @before)
      turn = DateTime.add(@before, 600)
      works = engineer("UserPromptSubmit", at: turn, from: "tech-lead")

      for ci <- ["success", "failure"] do
        assert Stops.changes(open, view(ci: ci, pull: 12, engineer: works), @now) ==
                 [{:end, @now, "ci"}]
      end

      assert [{:end, @now, "ci"}, {:start, %{cause: "ci-failed", began_at: @now}}] =
               Stops.changes(
                 open,
                 view(ci: "failure", pull: 12, engineer: engineer("Stop", at: turn)),
                 @now
               )
    end

    # conductor#747 leaves the Stop past "No CI started after" as it is: it follows the Engineer.
    test "A Stop past No CI started ends at the Engineer's next prompt, and a push alone does not end it" do
      over = DateTime.add(@before, 600)
      checks = %{commit: "c0ffee1", checks: ["test"], over: over}
      idle = view(engineer: engineer("Stop"), unreported: checks)

      assert [{:end, ^over, "ci"}, {:start, stalled}] =
               Stops.changes(open("ci-running", @before), idle, @now)

      assert Stops.ender(stalled) == "tech-lead"
      assert Stops.changes(stalled, Map.put(idle, :pushed_at, @now), @now) == []

      prompt = engineer("UserPromptSubmit", at: @now, from: "tech-lead")

      assert Stops.changes(stalled, view(engineer: prompt, unreported: checks), @now) ==
               [{:end, @now, "tech-lead"}]
    end

    test "A tool that runs after a dialog ends the asking Stop at its time, by the Owner" do
      ran = engineer("PostToolUse", at: @now)

      assert Stops.changes(open("owner-decision", @before), view(engineer: ran), @now) ==
               [{:end, @now, "owner"}]
    end

    test "A tool that runs with no dialog before it ends the Stop by the Engineer" do
      ran = engineer("PostToolUse", at: @now)

      assert Stops.changes(open("no-reason", @before), view(engineer: ran), @now) ==
               [{:end, @now, "engineer"}]
    end

    test "The Engineer that worked by itself and stopped again ends the Stop, and starts the next" do
      again = engineer("Stop", at: @now, text: "Pushed.")

      assert [{:end, @now, "engineer"}, {:start, %{cause: "ci-running", began_at: @now}}] =
               Stops.changes(
                 open("no-reason", @before),
                 view(engineer: again, ci: "pending"),
                 @now
               )
    end

    test "A Fact of the Card that changes the Cause ends the Stop now, by card-changed" do
      idle = engineer("Stop", text: "Pushed.")

      assert [{:end, @now, "card-changed"}, {:start, %{cause: "ci-running", began_at: @now}}] =
               Stops.changes(
                 open("ci-failed", DateTime.add(@before, 60)),
                 view(engineer: idle, ci: "pending"),
                 @now
               )
    end

    test "A Card with no session whose Cause changes ends the Stop now, by card-changed" do
      assert [{:end, @now, "card-changed"}, {:start, %{cause: "ci-running"}}] =
               Stops.changes(open("ci-failed", @before), view(ci: "pending"), @now)
    end

    # conductor#536: CI ends a ci-running Stop, also after a later hook of the Engineer.
    test "CI's end of a ci-running Stop names CI, the ender of its Cause" do
      idle = engineer("Stop", text: "Pushed.")

      assert [{:end, @now, "ci"}, {:start, %{cause: "ci-failed", began_at: @now}}] =
               Stops.changes(
                 open("ci-running", DateTime.add(@before, 60)),
                 view(engineer: idle, ci: "failure"),
                 @now
               )

      assert [{:end, @now, "ci"}, {:start, %{cause: "ci-failed"}}] =
               Stops.changes(open("ci-running", @before), view(ci: "failure"), @now)
    end

    test "A closed Card ends its Stop by card-closed; its session's end ends session-not-ended" do
      assert [{:end, @now, "card-closed"}, {:start, %{cause: "session-not-ended"}}] =
               Stops.changes(
                 open("merge-not-run", @before),
                 view(stage: :done, engineer: engineer("Stop"), ending?: true),
                 @now
               )

      assert Stops.changes(open("session-not-ended", @before), view(stage: :done), @now) ==
               [{:end, @now, "session-ended"}]
    end

    test "Boundaries: a long last message is cut to 4,000 characters" do
      long = engineer("Stop", text: String.duplicate("a", 5000))

      assert [{:start, %{text: text}}] =
               Stops.changes(nil, view(engineer: long, ci: "pending"), @now)

      assert String.length(text) == 4000
    end
  end

  # conductor#496: the moments after a move into Build, a start and a branch update name their waiter, and the no-Rule
  # fallback waits its full budget from the Card's newest Command.
  describe "the moments after a Command name their waiter (conductor#496)" do
    defp acted(command, ago), do: %{command: command, at: DateTime.add(@now, -ago)}

    test "the no-Rule fallback waits its full budget from the newest Command, and names it" do
      # alton-atland-site#32: a Card in Build with no Engineer, which the Build queue does not hold.
      moved = [waiting?: false, acted: acted("move_into_build", 5)]
      assert cause(view(moved), @now) == nil
      assert cause(view(moved ++ [acted: acted("move_into_build", 599)]), @now) == nil

      # 600 seconds after the move the budget ends: the Stop starts then, and its text names the move and its time.
      moved_at = DateTime.add(@now, -600)

      assert [{:start, %{cause: "conductor-error", began_at: @now, text: text}}] =
               Stops.changes(nil, view(moved ++ [acted: acted("move_into_build", 600)]), @now)

      assert text =~ "its newest Command is `move_into_build` at " <> OwnerTime.format(moved_at)

      # The later known time wins: a newer state start.
      idle = engineer("Stop", at: DateTime.add(@now, -60))

      assert cause(
               view(engineer: idle, ci: "success", pull: 12, acted: acted("move_card", 900)),
               @now
             ) == nil

      # Zero: with no time known at all, the fallback claims no time and starts no Stop (conductor#545: no floor of
      # Conductor's start).
      assert cause(view(waiting?: false, acted: nil), @now) == nil

      # A state start alone, with no Command: the text names no Command.
      long_idle = engineer("Stop", at: DateTime.add(@now, -700))

      assert [{:start, %{cause: "conductor-error", text: alone}}] =
               Stops.changes(
                 nil,
                 view(engineer: long_idle, ci: "success", pull: 12, acted: nil),
                 @now
               )

      assert alone =~ "for 10 minutes. Conductor has a bug."
    end

    test "a start of the Engineer that is done waits on the Engineer, within the start budget" do
      # Oban completed the start: its job's insert time is `started` (conductor#533).
      started = [waiting?: false, acted: acted("start_engineer", 240), started: ago(240)]
      assert cause(view(started), @now) == nil
      assert cause(view(started ++ [engineer: engineer(nil)]), @now) == nil

      assert cause(
               view(started ++ [acted: acted("restart_engineer", 60), started: ago(60)]),
               @now
             ) == nil

      # Past the start budget the Engineer did not start, from the end of the budget.
      late = acted("start_engineer", 400)
      over = DateTime.add(late.at, 300)

      assert cause(view(waiting?: false, acted: late, started: late.at), @now) ==
               {"engineer-not-started", over}

      # A Card that the Build queue holds waits its turn, whatever start ran before (conductor#533).
      assert {"engineer-waiting", _since} =
               cause(view(waiting?: true, acted: late, started: late.at), @now)

      # Boundaries: a start with no queue time (`started`), or a Command that starts no session, keeps the fallback.
      assert cause(view(waiting?: false, acted: acted("start_engineer", 240)), @now) == nil

      assert cause(view(waiting?: false, acted: acted("start_engineer", 700)), @now) ==
               {"conductor-error", DateTime.add(@now, -100)}

      # In Review the start names no Engineer's wait: the fallback runs from that Command, 400 seconds ago.
      assert cause(view(stage: :review, acted: late, started: late.at), @now) == nil
    end

    test "a pull request whose newest commit has no CI status waits on CI" do
      # Dendral-Platform#891: Conductor updated the branch of a Card in Review, and CI has not reported yet. The walk
      # stops at CIEnded, a Check of BuildToReview, so its Stage is Build (conductor#531).
      update = acted("update_branch", 120)

      assert cause(view(stage: :build, pull: 12, ci: nil, acted: update), @now) ==
               {"ci-running", @now}

      idle = engineer("Stop")
      assert cause(view(engineer: idle, pull: 12, ci: nil), @now) == {"ci-running", @before}

      # Boundaries: no pull request, or a CI status, keeps the other Rules.
      assert cause(view(engineer: idle, pull: nil, ci: nil), @now) ==
               {"tech-lead-decision", @before}

      assert cause(view(engineer: idle, pull: 12, ci: "failure"), @now) == {"ci-failed", @before}
      assert Stops.words("ci-running") == "waiting on CI"
    end
  end

  # conductor#492: each state of a Card names who it waits on. Conductor acts while a Command of the Card is in flight,
  # an Engineer waits on its own background job, a Card that no Rule names waits on Conductor's next Command, a new Stop
  # never starts before the end of the last one, and a refusal ends at the time of its answer.
  describe "each state names its waiter (conductor#492)" do
    test "Conductor acts: a Command in flight gives no Stop, then conductor-error past the acting budget" do
      acting = %{command: "fresh_start", since: DateTime.add(@now, -60)}
      idle = engineer("Stop", text: "Done.", at: DateTime.add(@now, -120))

      # The Card of conductor#485: in Build, its Engineer idle, CI green and its pull request open.
      state = [engineer: idle, ci: "success", pull: 12, acting: acting]
      assert cause(view(state), @now) == nil
      assert cause(view([stage: :review] ++ state), @now) == nil

      # A merge in flight past the merge budget is no merge-not-run.
      merging = %{command: "merge_pull_request", since: DateTime.add(@now, -30)}

      assert cause(
               view(stage: :review, ci: "success", green_since: @before, acting: merging),
               @now
             ) == nil

      # Past the acting budget the Command hangs: conductor-error from the end of the budget, with its text.
      hangs = %{command: "fresh_start", since: @before}

      assert [{:start, %{cause: "conductor-error", began_at: @past, text: text}}] =
               Stops.changes(nil, view(state ++ [acting: hangs]), @now)

      assert text =~ "`fresh_start`"
      assert text =~ "past its time budget of 10 minutes"
    end

    test "Conductor acts: the Rules before it still win, and an open dialog stays the Owner's" do
      acting = %{command: "notify_engineer", since: DateTime.add(@now, -60)}

      assert cause(view(engineer: engineer("Notification"), acting: acting), @now) ==
               {"owner-decision", @before}

      assert {"conductor-error", nil} =
               cause(
                 view(conductor_error: "The Command `review_code` failed.", acting: acting),
                 @now
               )
               |> then(fn {cause, _at} -> {cause, nil} end)

      assert cause(view(stage: :draft, spec: ["no section ### Story"], acting: acting), @now) ==
               {"spec-invalid", @now}

      # Zero: no Command in flight keeps every other Rule.
      assert cause(view(engineer: engineer("Stop"), ci: "pending", acting: nil), @now) ==
               {"ci-running", @before}
    end

    test "an Engineer that waits on its own background job gives no person's decision and no no-reason" do
      for jobs <- [1, 3] do
        waits = engineer("Stop", text: "Tests run.", jobs: jobs)
        assert cause(view(engineer: waits, pull: nil), @now) == nil
        assert cause(view(engineer: waits, pull: 12, ci: "success"), @now) == nil
        # CI and the other named Causes stay.
        assert cause(view(engineer: waits, ci: "pending"), @now) == {"ci-running", @before}
        assert cause(view(engineer: waits, ci: "failure"), @now) == {"ci-failed", @before}
        # An open dialog stays the Owner's.
        assert cause(view(engineer: engineer("Notification", jobs: jobs)), @now) ==
                 {"owner-decision", @before}
      end

      # Zero: with no job the idle Engineer of a Card with no pull request waits on a person: the TechLead.
      assert cause(view(engineer: engineer("Stop", jobs: 0), pull: nil), @now) ==
               {"tech-lead-decision", @before}
    end

    test "a Card that no Rule names waits on Conductor's next Command, then is conductor-error" do
      idle = engineer("Stop", text: "Done.", at: DateTime.add(@now, -60))
      assert cause(view(engineer: idle, ci: "success", pull: 12), @now) == nil

      assert [{:start, %{cause: "conductor-error", began_at: @past, text: text}}] =
               Stops.changes(nil, view(engineer: engineer("Stop"), ci: "success", pull: 12), @now)

      assert text =~ "waits on Conductor's next Command, and Conductor ran none for 10 minutes"

      # A state with no known start waits from the StateKeeper's first Clock Fact (conductor#496).
      assert cause(view(ci: "success", pull: 12), @now) == {"conductor-error", @past}
    end

    test "Known.named/2 turns only no-reason into Conductor's next Command; each other Cause stays" do
      assert Known.named("no-reason", false) == nil
      assert Known.named("no-reason", true) == "conductor-error"

      for cause <- ["ci-running", "owner-decision", nil, :unknown],
          over? <- [true, false],
          do: assert(Known.named(cause, over?) == cause)
    end

    test "a new Stop never starts before the end of the newest ended Stop" do
      # conductor#485: the ci-running Stop ended at 09:20:05, and the last hook came at 09:12:22.
      hook = ~U[2026-12-16 09:12:22Z]
      ended = ~U[2026-12-16 09:20:05Z]
      now = ~U[2026-12-16 09:21:35Z]
      idle = engineer("Stop", at: hook)

      assert [{:start, %{cause: "ci-failed", began_at: ^ended}}] =
               Stops.changes(nil, view(engineer: idle, ci: "failure", ended_at: ended), now)

      # A state that began after the end keeps its own start.
      later = engineer("Stop", at: DateTime.add(ended, 30))

      assert [{:start, %{began_at: began_at}}] =
               Stops.changes(nil, view(engineer: later, ci: "failure", ended_at: ended), now)

      assert began_at == DateTime.add(ended, 30)

      # With an open Stop that began at 09:12:26, the change at 09:20:05 starts the new Stop then.
      changed = ~U[2026-12-16 09:20:05Z]

      assert [{:end, ^changed, _by}, {:start, %{began_at: ^changed}}] =
               Stops.changes(
                 open("ci-running", ~U[2026-12-16 09:12:26Z]),
                 view(engineer: idle, ci: "failure"),
                 changed
               )
    end

    # conductor#512: the Stop of a refusal holds only while the Engineer is stuck on it. Once a later hook moved the
    # Engineer past it, the Stop ends, ended by the Engineer, and the state of the current Facts starts.
    test "a guard-refused Stop ends once the Engineer moved past the refusal, and the current Facts give the next" do
      refusal = %Refusal{
        card: "conductor#1",
        tool: "Bash",
        command: "npm i left-pad",
        reason: "[R]",
        at: 0
      }

      stuck = engineer("Stop", at: @before, refused: refusal, stuck: :turn_ended)
      turn_end = DateTime.add(@before, 360)
      moved_on = engineer("Stop", at: turn_end)

      # Stuck: the Stop stays.
      assert Stops.changes(
               open("guard-refused", @before),
               view(engineer: stuck, refused: refusal),
               @now
             ) ==
               []

      # Moved past, then pushed and ended its turn: the Stop ends at that turn end, and CI is the next wait.
      assert [
               {:end, ^turn_end, "engineer"},
               {:start, %{cause: "ci-running", began_at: ^turn_end}}
             ] =
               Stops.changes(
                 open("guard-refused", @before),
                 view(engineer: moved_on, ci: "pending"),
                 @now
               )

      # Moved past while it works: the Stop ends now, and none starts.
      working = engineer("UserPromptSubmit", at: @before, from: "tech-lead")

      assert Stops.changes(open("guard-refused", @before), view(engineer: working), @now) ==
               [{:end, @now, "engineer"}]

      # Moved past while an unread Fact hides the Cause: the Stop ends, and none starts until the Fact is read.
      assert Stops.changes(
               open("guard-refused", @before),
               view(engineer: moved_on, waiting?: :unknown),
               @now
             ) == [{:end, @now, "engineer"}]
    end
  end

  # conductor#83: the time budget of each Cause, and what the Owner sees of an open Stop at each Clock Fact.
  describe "notices/3" do
    test "Zero: no open Stop gives no notice" do
      assert Stops.notices(nil, [{:start, %{cause: "no-reason", began_at: @now}}], @now) == []
    end

    test "Boundaries: a Stop shows on the Card from 2 minutes on" do
      assert Stops.notices(open("ci-running", @now), [], DateTime.add(@now, 119)) == []
      assert Stops.notices(open("ci-running", @now), [], DateTime.add(@now, 120)) == [:shown]
    end

    test "Boundaries: a Stop becomes a Delay at its time budget, and only once" do
      at_budget = DateTime.add(@now, 900)

      assert Stops.notices(open("ci-failed", @now), [], DateTime.add(at_budget, -1)) == [:shown]
      assert Stops.notices(open("ci-failed", @now), [], at_budget) == [:shown, :delayed]

      delayed = Map.put(open("ci-failed", @now), :delayed_at, at_budget)
      assert Stops.notices(delayed, [], DateTime.add(at_budget, 10)) == [:shown]
    end

    test "Each Cause has its time budget; merge-not-run is a Delay at once" do
      budgets = %{
        "owner-decision" => 1800,
        "pull-request-unlinked" => 1800,
        "ci-running" => 1800,
        "ci-failed" => 900,
        "conductor-error" => 1800,
        "merge-not-run" => 0
      }

      for {cause, budget} <- budgets,
          do: assert(Stops.time_left(open(cause, @before), @before) == budget, cause)

      assert Stops.notices(open("merge-not-run", @now), [], @now) == [:delayed]

      # conductor#536: no-reason is no Cause, so its old Stops get no budget.
      assert Stops.time_left(open("no-reason", @before), @now) == nil
    end

    # conductor#536: the budget keys in config are the one list of Causes.
    test "Each budget key in config is one Cause, with its words and its pill" do
      budgets = Application.fetch_env!(:conductor, Stops)[:budgets]
      assert map_size(budgets) > 0

      for cause <- Map.keys(budgets) do
        assert is_binary(Stops.words(cause)), cause
        assert {word, kind} = Stops.pill(cause)
        assert is_binary(word) and is_atom(kind), cause
      end

      # Each Cause that a Rule starts is a budget key; no-reason is none since conductor#492.
      refute Map.has_key?(budgets, "no-reason")
      assert Map.has_key?(budgets, "pull-request-unlinked")

      # not-acknowledged has words and a pill, but no budget: it is no Stop.
      assert Stops.words("not-acknowledged") == "not seen by the TechLead"
      refute Map.has_key?(budgets, "not-acknowledged")
    end

    test "Interfaces: session-not-ended has no time budget, so it never becomes a Delay" do
      assert Stops.time_left(open("session-not-ended", @before), @now) == nil
      assert Stops.notices(open("session-not-ended", @before), [], @now) == [:shown]
    end

    test "Simple: the end of a Stop that showed, or that became a Delay, gives :ended" do
      ended = [{:end, DateTime.add(@now, 30), "owner"}]
      assert Stops.notices(open("no-reason", @now), ended, DateTime.add(@now, 40)) == []

      long = [{:end, DateTime.add(@now, 120), "owner"}]
      assert Stops.notices(open("no-reason", @now), long, DateTime.add(@now, 130)) == [:ended]

      delayed = Map.put(open("merge-not-run", @now), :delayed_at, @now)
      assert Stops.notices(delayed, ended, DateTime.add(@now, 40)) == [:ended]
    end

    test "The words of a Cause, as the Progress page shows them (conductor#182)" do
      assert Stops.words("ci-running") == "waiting on CI"
      assert Stops.words("owner-decision") == "waiting on the Owner"
    end

    test "The alert names the Cause and the start of the Stop" do
      alert = Stops.alert(open("owner-decision", ~U[2026-12-04 15:00:00Z]))
      assert alert =~ "waiting on the Owner"
      assert alert =~ "`owner-decision`"
      assert alert =~ "2026-12-04 10:00 AM EST"
    end

    # conductor#275: each Cause has its words, since the TechLead's list reads them at each Clock Fact.
    test "Each Cause has its words" do
      for cause <-
            ~w(owner-decision guard-refused blocked spec-invalid pull-request-unlinked ci-running ci-failed merge-not-run session-not-ended conductor-error no-reason not-acknowledged),
          do: assert(is_binary(Stops.words(cause)))
    end

    # conductor#275: the Delay names who must act.
    test "The alert of a Cause that the TechLead ends names the TechLead" do
      for cause <-
            ~w(no-reason ci-failed conductor-error spec-invalid merge-not-run tech-lead-decision guard-refused),
          do:
            assert(
              Stops.alert(open(cause, @now)) =~ "The TechLead must act, or Conductor has a bug."
            )
    end

    # conductor#650: the alert names who must act by the one ender of the Stop (`Stops.ender/1`), whatever the Stage
    # of the Card and the Check that stops its walk.
    test "The alert of a Stop that the Owner ends names the Owner" do
      for cause <- ~w(owner-decision),
          stage <- [:build, :review],
          stopped_at <- [
            nil,
            {CodeReviewPassed, :fail},
            {Reversible, :wait},
            {CIGreen, :fail},
            {MasterCurrent, :wait}
          ] do
        alert =
          open(cause, @now)
          |> Map.put(:stage, stage)
          |> Map.put(:stopped_at, stopped_at)
          |> Stops.alert()

        assert alert =~ "The Owner must act.", cause
        refute alert =~ "The TechLead must act", cause
      end
    end

    # conductor#652: an Irreversible Card with no grant of its merge waits in Build at Reversible, on the Owner.
    test "The alert of an Irreversible Card that waits in Build on the Owner's grant names the Owner" do
      waiting =
        open("owner-decision", @now)
        |> Map.put(:stage, :build)
        |> Map.put(:stopped_at, {Reversible, :wait})

      assert Stops.alert(waiting) =~ "The Owner must act."
      refute Stops.alert(waiting) =~ "The TechLead must act"
    end

    # conductor#782: the first line of the Owner's email.
    test "The act of a Stop that the Owner ends comes from what the Card waits on, never from the Engineer's words" do
      open = Map.merge(open("owner-decision", @now), %{card: "conductor#1", text: "Done."})
      idle = view(engineer: engineer("Stop", text: "Done."))
      asks = view(engineer: engineer("Notification", text: "May I run it?"))
      merge = Map.put(idle, :irreversible?, true)

      assert Stops.act(open, merge) ==
               ~s(Approve the merge: write "merge conductor#1" in the TechLead's chat.)

      assert Stops.act(open, Map.put(merge, :label_off, "conductor#1")) == Stops.act(open, merge)

      assert Stops.act(open, Map.put(idle, :owner_step, "OWNER STEP: make a")) ==
               "OWNER STEP: make a"

      assert Stops.act(open, asks) =~ "Answer the dialog that the Engineer opened at 2026-"
      assert Stops.act(open, asks) =~ ": May I run it?"

      # Exceptions: no known source, and a Stop that the Owner does not end.
      assert Stops.act(open, idle) == "Read the last comment of the Card."
      assert Stops.act(%{open | cause: "ci-failed"}, merge) == nil
    end

    test "The alert of a machine's Stop names the machine and the TechLead" do
      assert Stops.alert(open("ci-running", @now)) =~
               "CI did not end it in time: the TechLead must act."

      blocked =
        Map.put(open("blocked", @now), :text, ~s(Waits on conductor#9 "B", in Review for 1 day.))

      assert Stops.alert(blocked) =~
               "The blocker did not end it in time: the TechLead must act."

      # A ci-running Stop past "No CI started after" waits on the TechLead itself.
      past =
        Map.put(
          open("ci-running", @now),
          :text,
          "No CI started on commit c in time: these required checks have no status: test."
        )

      assert Stops.alert(past) =~ "The TechLead must act, or Conductor has a bug."
    end
  end

  describe "pill/1 (conductor#453)" do
    test "gives each Cause a short word and a kind, in the order of the mockup's status table" do
      assert Stops.pill("ci-running") == {"CI", :machine}
      assert Stops.pill("ci-failed") == {"CI red", :broke}
      assert Stops.pill(:working) == {"Working", :moving}
      assert Stops.pill("no-reason") == {"Stopped", :not_running}
      assert Stops.pill("logged-out") == {"Logged out", :broke}
    end

    test "has a pill for each Cause that has words" do
      for cause <-
            ~w(no-reason owner-decision guard-refused ci-running ci-failed conductor-error merge-not-run engineer-not-started
                      session-not-ended spec-invalid blocked pull-request-unlinked engineer-waiting merge-waiting not-acknowledged
                      logged-out) do
        assert {word, kind} = Stops.pill(cause)
        assert String.length(word) <= 10
        assert kind in [:moving, :machine, :person, :broke, :not_running]
      end
    end

    test "raises on a state with no pill" do
      assert_raise KeyError, fn -> Stops.pill("no-such-cause") end
    end
  end

  # The time `seconds` before @now.
  defp ago(seconds), do: DateTime.add(@now, -seconds)
end
