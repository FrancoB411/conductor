defmodule Conductor.Core.CommandPickerTest do
  @moduledoc "The CommandPicker picks Commands from the Event alone (lib/conductor/core/command_picker.ex)."

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.CapacityChanged
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.EngineerEnded
  alias Conductor.Core.Events.InputArrived
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.ValidSpec

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  doctest CommandPicker, only: [later?: 2, columns: 2, after_end: 2]

  test "an Event that names the merge as its fix gives one merge Command of its newest commit" do
    event = %CardChanged{
      card: "c#1",
      stage: :review,
      fix: :merge_pull_request,
      fingerprint: "v1:abc",
      head: "c0ffee1"
    }

    assert CommandPicker.pick(event) == [
             %{
               command: :merge_pull_request,
               card: "c#1",
               fingerprint: "v1:abc",
               head: "c0ffee1",
               fix: true
             }
           ]

    assert CommandPicker.pick(event) == CommandPicker.pick(event)

    # The same Event of a Card in Build gives no merge: only ReviewToDone names the merge (conductor#408).
    refute Enum.any?(
             CommandPicker.pick(%{event | stage: :build}),
             &(&1.command == :merge_pull_request)
           )
  end

  test "an Event with no fix, or with no fingerprint, gives no fix Command" do
    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :build}) == []

    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :review, fix: :merge_pull_request}) ==
             []
  end

  test "no Event of a Card gives a start of its Engineer: the Build queue does (conductor#203)" do
    for stage <- [:draft, :build, :review, :done], fix <- [nil, :start_engineer] do
      event = %CardChanged{card: "c#1", stage: stage, fix: fix, column: column(stage)}
      refute Enum.any?(CommandPicker.pick(event), &(&1.command == :start_engineer))
    end
  end

  describe "admit/1, the start of the Engineers of the Build queue (conductor#203)" do
    test "the top waiting Cards get an Engineer while fewer Engineers than the limit run" do
      queue = %BuildQueue{waiting: ["c#3", "c#1", "c#2"], running: 1, limit: 3}

      assert CommandPicker.admit(queue) == [
               %{command: :start_engineer, card: "c#3", fingerprint: "c#3:start_engineer"},
               %{command: :start_engineer, card: "c#1", fingerprint: "c#1:start_engineer"}
             ]
    end

    # conductor#654: a Card whose Engineer ended waits again, and its start names the session that it follows.
    test "a Card whose session ended gets a start keyed by that end; a Card never started gets the first key" do
      queue = %BuildQueue{waiting: ["c#3", "c#1"], running: 0, limit: 2, ends: %{"c#3" => "41"}}

      assert queue |> CommandPicker.admit() |> CommandPicker.after_end(queue) == [
               %{command: :start_engineer, card: "c#3", fingerprint: "c#3:start_engineer:41"},
               %{command: :start_engineer, card: "c#1", fingerprint: "c#1:start_engineer"}
             ]

      # The next end of the same Card follows a newer start, so it gets a new key.
      later = %BuildQueue{queue | waiting: ["c#3"], ends: %{"c#3" => "57"}}

      assert [%{fingerprint: "c#3:start_engineer:57"}] =
               later |> CommandPicker.admit() |> CommandPicker.after_end(later)
    end

    test "at the limit, or over it, no Card gets an Engineer" do
      assert CommandPicker.admit(%BuildQueue{waiting: ["c#1"], running: 2, limit: 2}) == []
      assert CommandPicker.admit(%BuildQueue{waiting: ["c#1"], running: 5, limit: 2}) == []
      assert CommandPicker.admit(%BuildQueue{waiting: [], running: 0, limit: 2}) == []
    end

    # "The Engineer limit bounds every start" (conductor#654): the first start of a Card and each start after an end.
    property "for any Cards in Build, any ends and any limit, it never starts more Engineers than the limit" do
      check all(
              waiting <- uniq_list_of(string(:alphanumeric, min_length: 1), max_length: 12),
              ended <- list_of(boolean(), length: length(waiting)),
              running <- integer(0..10),
              limit <- integer(1..10)
            ) do
        ends =
          for {{card, true}, id} <- waiting |> Enum.zip(ended) |> Enum.with_index(1),
              into: %{},
              do: {card, Integer.to_string(id)}

        queue = %BuildQueue{waiting: waiting, running: running, limit: limit, ends: ends}
        starts = queue |> CommandPicker.admit() |> CommandPicker.after_end(queue)

        assert running + length(starts) <= max(limit, running)
        assert Enum.all?(starts, &(&1.command == :start_engineer))
        # The starts go to the top waiting Cards, in Board order.
        assert Enum.map(starts, & &1.card) == Enum.take(waiting, length(starts))
        # A free place never stays empty while a Card waits.
        assert length(starts) == min(length(waiting), max(limit - running, 0))
        # Each start names the end that it follows, so each end gets one start.
        for %{card: card, fingerprint: fingerprint} <- starts do
          assert fingerprint ==
                   if(ends[card],
                     do: "#{card}:start_engineer:#{ends[card]}",
                     else: "#{card}:start_engineer"
                   )
        end
      end
    end
  end

  describe "admit/1, the merge queue of each repo (conductor#548)" do
    test "the head of each repo that no Card holds gets update_branch; a held repo and the Cards behind get none" do
      queue = %BuildQueue{
        waiting: [],
        running: 0,
        limit: 2,
        merging: [
          %{
            repo: "c",
            held: false,
            order: [
              %{card: "c#2", head: "aa", master: "m1"},
              %{card: "c#1", head: "bb", master: "m1"}
            ]
          },
          %{repo: "d", held: true, order: [%{card: "d#1", head: "cc", master: "m2"}]},
          %{repo: "e", held: false, order: [%{card: "e#4", head: "dd", master: "m3"}]}
        ]
      }

      # Each update names the master commit that its branch lacks, so a newer master keys a new update (conductor#574).
      assert CommandPicker.admit(queue) == [
               %{
                 command: :update_branch,
                 card: "c#2",
                 fingerprint: "aa",
                 head: "aa",
                 master: "m1",
                 fix: true
               },
               %{
                 command: :update_branch,
                 card: "e#4",
                 fingerprint: "dd",
                 head: "dd",
                 master: "m3",
                 fix: true
               }
             ]
    end

    test "the starts of the Engineers come first, and the limit does not bound the updates" do
      queue = %BuildQueue{
        waiting: ["c#9"],
        running: 2,
        limit: 2,
        merging: [%{repo: "c", held: false, order: [%{card: "c#2", head: "aa"}]}]
      }

      assert [%{command: :update_branch, card: "c#2"}] = CommandPicker.admit(queue)
    end
  end

  test "a Stage later than the Card's column gives a move to the column of the Stage, never a move back" do
    review = %CardChanged{card: "c#1", stage: :review, column: "Build"}

    assert CommandPicker.pick(review) == [
             %{command: :move_card, card: "c#1", fingerprint: "c#1:review", column: "Review"}
           ]

    done = %CardChanged{card: "c#1", stage: :done, column: "Review"}

    assert CommandPicker.pick(done) == [
             %{command: :move_card, card: "c#1", fingerprint: "c#1:done", column: "Done"}
           ]

    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :review, column: "Review"}) == []

    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :build, column: "Review"}) == []

    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :done, column: "Backlog"}) == []
  end

  # conductor#171: the walk of a merged Card gives Done with no fix, so the CommandPicker moves it and tells nothing,
  # even when CI failed on its newest commit.
  test "a merged Card in Build or Review gives the move to Done, and no prompt of a red CI" do
    merged = %PullRequest{card: "c#1", number: 1, head: "bad0001", ci: "failure", merged: true}

    for column <- ["Build", "Review"] do
      {walk, _results} =
        ValidSpec.walk(
          "c#1",
          %{column: column, approved: @approved, pull_request: merged},
          %{}
        )

      event =
        struct!(
          CardChanged,
          Map.merge(walk, %{
            card: "c#1",
            column: column,
            head: "bad0001",
            failed_commits: ["bad0001"]
          })
        )

      assert CommandPicker.pick(event) == [
               %{command: :move_card, card: "c#1", fingerprint: "c#1:done", column: "Done"}
             ],
             column
    end
  end

  # Before conductor#408 this Event gave no merge, as `pick/2` turned the merge off unless the caller passed
  # `merge?: true`. Both callers did, so the merge of a Card in Review comes with its move now, as in production.
  test "a green pull request of a Card in Review whose column is Build gives the merge and the move to Review" do
    event = %CardChanged{
      card: "c#1",
      stage: :review,
      fix: :merge_pull_request,
      fingerprint: "abc",
      head: "c0ffee1",
      column: "Build"
    }

    assert CommandPicker.pick(event) == [
             %{
               command: :merge_pull_request,
               card: "c#1",
               fingerprint: "abc",
               head: "c0ffee1",
               fix: true
             },
             %{command: :move_card, card: "c#1", fingerprint: "c#1:review", column: "Review"}
           ]
  end

  test "later?/2 puts each Stage after the columns of the earlier Stages, the one column order of Conductor (conductor#525)" do
    stages = [:draft, :build, :review, :done]

    for {stage, stage_rank} <- Enum.with_index(stages),
        {column_stage, column_rank} <- Enum.with_index(stages) do
      assert CommandPicker.later?(stage, column(column_stage)) == stage_rank > column_rank,
             "#{stage} against the column #{column(column_stage)}"
    end

    # A column of no Stage, a column that the Board Sensor has not read, and a Stage that is not one of the four.
    for stage <- stages,
        column <- ["Backlog", nil],
        do: refute(CommandPicker.later?(stage, column))

    for column <- ["Draft", "Build", "Review", "Done"],
        do: refute(CommandPicker.later?(:gone, column))
  end

  # conductor#587: each module reads the Board columns from `columns/2`.
  test "columns/2 gives the column of each Stage from one Stage to another, and none when the second comes first" do
    assert CommandPicker.columns(:draft, :done) == ["Draft", "Build", "Review", "Done"]
    assert CommandPicker.columns(:build, :build) == ["Build"]
    assert CommandPicker.columns(:review, :build) == []
  end

  test "a Stage that is not one of the four gives no move" do
    assert CommandPicker.pick(%CardChanged{card: "c#1", stage: :unknown, column: "Draft"}) == []
  end

  test "an open pull request whose CI is pending or failed gives no move of a Card in Build" do
    for {ci, commands} <- [
          {"pending", []},
          {"failure", [:tell_engineer]}
        ] do
      pull_request = %Conductor.Core.Facts.PullRequest{
        card: "c#1",
        number: 1,
        head: "abc",
        ci: ci,
        ci_commit: "abc"
      }

      {walk, _results} =
        ValidSpec.walk(
          "c#1",
          %{column: "Build", approved: @approved, pull_request: pull_request},
          %{}
        )

      # A CardChanged holds no Check: the walk names it for the Reason of a move back only (conductor#59).
      event =
        struct!(
          CardChanged,
          Map.merge(Map.delete(walk, :check), %{card: "c#1", column: "Build", head: "abc"})
        )

      # The fingerprint of the walk is that of CIGreen; ObanUniqueJob keys the tell by its commit (conductor#574).
      assert Enum.map(CommandPicker.pick(event), & &1.command) == commands, ci
      for command <- CommandPicker.pick(event), do: assert(command.commit == "abc")
    end
  end

  describe "the prompt of a red CI (conductor#66)" do
    test "a first red commit gives one TellEngineer, which names the commit" do
      event = %CardChanged{
        card: "c#1",
        stage: :build,
        fix: :tell_engineer,
        fingerprint: "v1:ci-green",
        head: "a",
        column: "Build",
        failed_commits: ["a"]
      }

      assert CommandPicker.pick(event) == [
               %{
                 command: :tell_engineer,
                 card: "c#1",
                 fingerprint: "v1:ci-green",
                 commit: "a",
                 fix: true
               }
             ]
    end

    test "a second red commit gives the Fresh Start and no TellEngineer" do
      event = %CardChanged{
        card: "c#1",
        stage: :build,
        fix: :tell_engineer,
        fingerprint: "b",
        column: "Build",
        failed_commits: ["a", "b"]
      }

      assert CommandPicker.pick(event) == [
               %{command: :fresh_start, card: "c#1", fingerprint: "c#1:fresh-start:b"}
             ]
    end

    test "a TellEngineer with no commit gives no TellEngineer" do
      event = %CardChanged{card: "c#1", stage: :build, fix: :tell_engineer, column: "Build"}
      assert CommandPicker.pick(event) == []
    end

    # conductor#674: an Engineer gets a Fresh Start only for a failure it can fix. When each failed job of the newest
    # commit names an Owner step, only the Owner clears it.
    test "a red commit whose failed jobs each name an Owner step gives no TellEngineer and no Fresh Start" do
      step = "OWNER STEP: make review-writes REPO=Dendral-Platform PR=954"

      for failed <- [["a"], ["a", "b"], ["a", "b", "c"]] do
        event = %CardChanged{
          card: "c#1",
          stage: :build,
          fix: :tell_engineer,
          fingerprint: "v1:ci-green",
          head: List.last(failed),
          column: "Build",
          failed_commits: failed,
          owner_step: step
        }

        assert CommandPicker.pick(event) == [], inspect(failed)

        # The same Event with no Owner step tells the Engineer, or gives it the Fresh Start.
        assert [%{command: command} | _] = CommandPicker.pick(%{event | owner_step: nil})
        assert command in [:tell_engineer, :fresh_start]
      end
    end
  end

  describe "the Fresh Start" do
    test "CI failed on one commit only: no Fresh Start" do
      event = %CardChanged{card: "c#1", stage: :build, column: "Build", failed_commits: ["a"]}
      assert CommandPicker.pick(event) == []
    end

    test "CI failed on a second commit: one Fresh Start, named for the newest failed commit" do
      event = %CardChanged{
        card: "c#1",
        stage: :build,
        column: "Build",
        failed_commits: ["a", "b"]
      }

      fresh_start = %{command: :fresh_start, card: "c#1", fingerprint: "c#1:fresh-start:b"}

      assert CommandPicker.pick(event) == [fresh_start]

      # The same failed commit, read again, gives the same fingerprint, so ObanUniqueJob drops the repeat.
      assert CommandPicker.pick(event) == [fresh_start]

      assert CommandPicker.pick(%{event | failed_commits: ["a", "b", "c"]}) == [
               %{fresh_start | fingerprint: "c#1:fresh-start:c"}
             ]
    end

    test "a Card past Build gives no Fresh Start" do
      for stage <- [:review, :done] do
        event = %CardChanged{
          card: "c#1",
          stage: stage,
          column: "Done",
          failed_commits: ["a", "b"]
        }

        assert for(%{command: :fresh_start} = command <- CommandPicker.pick(event), do: command) ==
                 []
      end
    end
  end

  describe "the code review (conductor#165)" do
    test "a Card in Build whose walk stops at the review gives one review of its newest commit (conductor#630)" do
      event = %CardChanged{
        card: "c#1",
        stage: :build,
        column: "Build",
        fix: :review_code,
        fingerprint: "v1:code-review-passed",
        head: "abc"
      }

      review = %{
        command: :review_code,
        card: "c#1",
        fingerprint: "v1:code-review-passed",
        head: "abc",
        fix: true
      }

      assert CommandPicker.pick(event) == [review]

      # With a review of the newest commit, the walk names no fingerprint, so no second review comes.
      assert CommandPicker.pick(%{event | fingerprint: nil}) == []

      # CodeReviewPassed stops a Card only in Build, so a Card in Draft, Review or Done gets none.
      assert CommandPicker.pick(%{event | stage: :review, column: "Review"}) == []
      assert CommandPicker.pick(%{event | stage: :draft, column: "Draft"}) == []
      assert CommandPicker.pick(%{event | stage: :done, column: "Done"}) == []
    end

    test "a failed review gives one Fresh Start that names the reviewed commit, and no Fresh Start of red CI" do
      event = %CardChanged{
        card: "c#1",
        stage: :build,
        column: "Review",
        fix: :fresh_start,
        fingerprint: "v1:review-not-failed",
        head: "abc",
        failed_commits: ["a", "b"]
      }

      fresh_start = %{
        command: :fresh_start,
        card: "c#1",
        fingerprint: "v1:review-not-failed",
        review: "abc",
        fix: true
      }

      assert CommandPicker.pick(event) == [fresh_start]
      assert CommandPicker.pick(%{event | failed_commits: []}) == [fresh_start]
    end
  end

  test "the end of a Card's work gives one Stop Command with the Card as its fingerprint, whether its Engineer runs or not (conductor#58, conductor#478)" do
    stop = %{command: :stop_engineer, card: "c#1", fingerprint: "c#1:stop_engineer"}

    for why <- [:done, :off_board], engineer? <- [true, false] do
      assert CommandPicker.stop(%WorkEnded{card: "c#1", why: why, engineer?: engineer?}) == [stop]
    end
  end

  test "the end of an Engineer gives one removal of the Building label, fingerprinted by that end (conductor#202)" do
    assert CommandPicker.unlabel(%EngineerEnded{card: "c#1", ended: "2026-12-05T15:00:00Z"}) == [
             %{
               command: :stop_engineer,
               card: "c#1",
               label_only: true,
               fingerprint: "c#1:engineer-ended:2026-12-05T15:00:00Z"
             }
           ]

    [first] = CommandPicker.unlabel(%EngineerEnded{card: "c#1", ended: "no-line"})
    [later] = CommandPicker.unlabel(%EngineerEnded{card: "c#1", ended: "2026-12-05T16:00:00Z"})
    assert first.fingerprint != later.fingerprint
  end

  test "a new Input gives one notice to the Engineer, fingerprinted by its key (conductor#57)" do
    event = %InputArrived{card: "c#1", key: "comment:7", input: "new_comment", detail: "Go."}

    assert CommandPicker.notify(event) == [
             %{
               command: :notify_engineer,
               card: "c#1",
               fingerprint: "c#1:input:comment:7",
               input: "new_comment",
               text: "Go."
             }
           ]
  end

  # Law 2.2.8 (docs/laws/core.md): a Delay of a Stop that the Owner ends alerts the Owner once, and no other change of
  # a Stop gives a Command, since the Progress page shows the state of each Card (conductor#182). A Delay that the
  # Owner does not end emails no one: it stays on the TechLead's list (conductor#650).
  test "show/1 alerts the Owner of each Delay that the Owner ends once, and gives no Command for a Stop that shows or ends" do
    event = fn change ->
      %StopChanged{
        card: "conductor#7",
        stop: 42,
        change: change,
        comment: "A Delay.",
        ender: "owner"
      }
    end

    for ender <- ["tech-lead", "ci", "build-queue", "conductor", "blocker"],
        do: assert(CommandPicker.show(%{event.(:delayed) | ender: ender}) == [])

    assert CommandPicker.show(event.(:delayed)) == [
             %{
               command: :report_delay,
               card: "conductor#7",
               fingerprint: "conductor#7:delay:42",
               text: "A Delay."
             }
           ]

    assert [%{command: :report_delay, fingerprint: "conductor#7:not-acknowledged:42"}] =
             CommandPicker.show(event.(:not_acknowledged))

    assert CommandPicker.show(event.(:shown)) == []
    assert CommandPicker.show(event.(:ended)) == []
  end

  # conductor#669: a capacity signal past its budget alerts the Owner once, however often the Sensor reads it.
  # The signal also moves around its budget of 85, and stays over 90% of it (76.5): it is one crossing.
  test "over_budget/1 picks ReportDelay once for an :over signal read 6 times that moves around its budget" do
    samples =
      for {value, n} <- Enum.with_index([90.0, 90.0, 90.0, 80.0, 86.0, 77.0], 1),
          do: {n * 600, value}

    {_kept, commands} =
      Enum.reduce(1..6, {%{}, []}, fn count, {kept, commands} ->
        signal = %{id: "server memory", kind: :memory, samples: Enum.take(samples, count)}
        {kept, events} = Crossings.put(kept, %{signals: [signal], missing: []}, %{})
        {kept, commands ++ Enum.flat_map(events, &CommandPicker.over_budget/1)}
      end)

    assert [
             %{
               command: :report_delay,
               card: "server memory",
               fingerprint: "server memory:over:600",
               text: "Conductor read server memory at 90% of 85%" <> _
             }
           ] = commands
  end

  test "over_budget/1 gives no Command for a warning, and one for each signal that crossed" do
    assert CommandPicker.over_budget(%CapacityChanged{crossed: []}) == []
    crossed = for signal <- ["a", "b"], do: %{signal: signal, text: "Go.", at: 1}

    assert [%{card: "a"}, %{card: "b"}] =
             CommandPicker.over_budget(%CapacityChanged{crossed: crossed})
  end

  # conductor#564: a lost login that Conductor ends restarts the Engineer once for each Stop; the restart writes the
  # login again. A lost login that the TechLead ends, after that restart, restarts nothing.
  test "show/1 restarts a logged-out Engineer once when its Stop shows and Conductor ends it" do
    event = fn ender ->
      %StopChanged{
        card: "conductor#7",
        stop: 42,
        change: :shown,
        cause: "logged-out",
        ender: ender
      }
    end

    assert CommandPicker.show(event.("conductor")) == [
             %{
               command: :restart_engineer,
               card: "conductor#7",
               fingerprint: "conductor#7:logged-out:42"
             }
           ]

    assert CommandPicker.show(event.("tech-lead")) == []
    assert CommandPicker.show(%{event.("conductor") | change: :ended}) == []
    assert CommandPicker.show(%{event.("conductor") | cause: "ci-running"}) == []
  end

  defp column(:draft), do: "Draft"
  defp column(:build), do: "Build"
  defp column(:review), do: "Review"
  defp column(:done), do: "Done"
end
