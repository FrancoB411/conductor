defmodule Conductor.Core.RunAgainTest do
  @moduledoc """
  A request to run a Check again (conductor#204): the `RunAgain` Fact finds its Check by name and makes no atom, the
  walk drops the saved result of that Check, and the walk names the time of the request.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Events
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.CheckRanAgain
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.ValidSpec
  alias Conductor.Runtime.CommandModules

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  @red %PullRequest{card: "c#1", number: 1, head: "abc", ci: "failure", ci_commit: "abc"}

  describe "the Fact finds its Check by name" do
    test "a Check's name gives its module and the time as text" do
      assert RunAgain.new("c#1", "CodeReviewPassed", 1_764_800_000) ==
               {:ok, %RunAgain{card: "c#1", check: CodeReviewPassed, at: "1764800000"}}
    end

    test "a name of no Check gives the list of names, and makes no atom" do
      name = "NoSuchCheck#{System.unique_integer([:positive])}"

      assert {:error, {:unknown_check, names}} = RunAgain.new("c#1", name, 1)
      assert names == Enum.sort(names)
      assert "CodeReviewPassed" in names and "CIGreen" in names
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "the names are each Check of the Transitions, once" do
      assert length(RunAgain.names()) == length(Lifecycle.checks())

      for check <- Lifecycle.checks() do
        name = check |> Module.split() |> List.last()
        assert name in RunAgain.names()
      end
    end

    test "a second request keeps the newest time of each Check" do
      facts =
        %{}
        |> Facts.put(%RunAgain{card: "c#1", check: CIGreen, at: "1"})
        |> Facts.put(%RunAgain{card: "c#1", check: CIEnded, at: "2"})
        |> Facts.put(%RunAgain{card: "c#1", check: CIGreen, at: "3"})

      assert facts.run_again == %{CIGreen => "3", CIEnded => "2"}
    end
  end

  describe "the walk drops the saved result" do
    test "a saved result stays until a request names its Check, and then the Check runs again" do
      facts = %{column: "Build", approved: @approved, pull_request: @red}
      plain = Fingerprinter.fingerprint(CIGreen, facts)

      # A wrong saved Pass: CI ended red. The walk reuses it while no request names CIGreen, so it walks past CIGreen
      # to the code review (conductor#630).
      saved = %{CIGreen => %{fingerprint: plain, result: :pass}}

      assert {%{stage: :build, check: CodeReviewPassed}, _results} =
               ValidSpec.walk("c#1", facts, saved)

      again = Map.put(facts, :run_again, %{CIGreen => "100"})
      {walk, results} = ValidSpec.walk("c#1", again, saved)

      assert walk == %{
               stage: :build,
               fix: :tell_engineer,
               fingerprint: plain,
               check: CIGreen,
               again: "100"
             }

      assert results[CIGreen] == %{fingerprint: plain <> ":again-100", result: :fail}
    end

    test "a request for a Check that does not stop the walk leaves the walk as it is" do
      facts = %{column: "Build", approved: @approved, pull_request: @red}
      {walk, _results} = ValidSpec.walk("c#1", facts, %{})

      assert {^walk, _results} =
               ValidSpec.walk("c#1", Map.put(facts, :run_again, %{CIEnded => "100"}), %{})
    end
  end

  describe "the Events of a request" do
    test "a walk that names a request gives CardChanged, then CheckRanAgain; another walk gives no CheckRanAgain" do
      card = %Card{card: "c#1", labels: [], updated_at: "2026-12-05T19:00:00Z"}
      facts = %{card: card, column: "Build", approved: @approved, pull_request: @red, spec: []}
      {before, _results} = ValidSpec.walk("c#1", facts, %{})
      again = Facts.put(facts, %RunAgain{card: "c#1", check: CIGreen, at: "100"})
      {walk, _results} = ValidSpec.walk("c#1", again, %{})

      assert [%CardChanged{fix: :tell_engineer}, ran_again] =
               Events.of_update("c#1", facts, again, before, walk)

      assert %CheckRanAgain{card: "c#1", again: "100", commands: [command]} = ran_again
      assert %{command: :tell_engineer, commit: "abc", again: "100", fix: true} = command

      # ObanUniqueJob keys the tell by its commit, with the time of the request (conductor#574).
      assert key(command) ==
               key(Map.delete(command, :again)) <> ":again-100"

      assert [%CardChanged{}] = Events.of_update("c#1", %{}, facts, nil, before)
    end
  end

  # conductor#473: the Card state of conductor#470 at 22:16 UTC on 2026-12-15. The review of 544dfbab failed one row
  # with fix tries left at 22:15:42, so the walk stopped at ReviewNotFailed, in Build, and CI passed on that commit.
  describe "a request to run CodeReviewPassed again on a failed review in Build" do
    @head "544dfbab"
    @failed %CodeReview{
      card: "c#1",
      commit: @head,
      round: 1,
      blocking: ["DOD 2"],
      verdict: "fail"
    }

    defp failed_review_facts do
      card = %Card{card: "c#1", labels: [], updated_at: "2026-12-15T22:00:00Z"}

      pull_request = %PullRequest{
        card: "c#1",
        number: 1,
        head: @head,
        ci: "success",
        ci_commit: @head
      }

      %{
        card: card,
        column: "Review",
        approved: @approved,
        pull_request: pull_request,
        spec: [],
        code_review: @failed
      }
    end

    test "the CommandPicker picks review_code of the same commit, keyed with the time of the request" do
      facts = failed_review_facts()
      {before, saved} = ValidSpec.walk("c#1", facts, %{})
      assert %{stage: :build, check: ReviewNotFailed, fix: :fresh_start} = before

      request = %RunAgain{card: "c#1", check: CodeReviewPassed, at: "1765837000"}
      again = Facts.put(facts, request)
      {walk, results} = ValidSpec.walk("c#1", again, saved)

      assert %{
               stage: :build,
               fix: :review_code,
               fingerprint: "v1:" <> _,
               check: CodeReviewPassed,
               again: "1765837000"
             } = walk

      events = Events.of_update("c#1", facts, again, before, walk)
      assert [%CardChanged{fix: :review_code}, %CheckRanAgain{commands: [command]}] = events

      # The review reads the Card text of the Facts (conductor#526).
      assert command == %{
               command: :review_code,
               card: "c#1",
               fingerprint: walk.fingerprint <> ":again-1765837000",
               head: @head,
               again: "1765837000",
               # The fix job names the Check of the request, so a restart rebuilds it (conductor#545).
               check: "CodeReviewPassed",
               card_text: facts.card.body,
               fix: true
             }

      # ObanUniqueJob keys the review by its commit, with the time of the request (conductor#574).
      assert key(command) ==
               key(Map.delete(command, :again)) <> ":again-1765837000"

      assert RunAgain.answer(request, walk, results, events) == :ran
    end

    test "a review that answers the request ends it, in any order, and a failed one keys the Fresh Start once more" do
      answer = %CodeReview{@failed | round: 2, again: "1765837000"}
      request = %RunAgain{card: "c#1", check: CodeReviewPassed, at: "1765837000"}

      first = failed_review_facts() |> Facts.put(request) |> Facts.put(answer)
      last = failed_review_facts() |> Facts.put(answer) |> Facts.put(request)
      refute Map.has_key?(first, :run_again)

      {walk, _results} = ValidSpec.walk("c#1", first, %{})
      assert {^walk, _results} = ValidSpec.walk("c#1", last, %{})

      assert %{
               stage: :build,
               fix: :fresh_start,
               fingerprint: "v1:" <> _,
               check: ReviewNotFailed,
               again: "1765837000"
             } = walk

      changed = %CardChanged{
        card: "c#1",
        stage: :build,
        fix: :fresh_start,
        fingerprint: walk.fingerprint,
        head: @head
      }

      assert [%CheckRanAgain{commands: [fresh_start]}] = CheckRanAgain.of([changed], walk)
      assert fresh_start.review == @head

      # ObanUniqueJob keys the Fresh Start by the reviewed commit, with the time of the request (conductor#574).
      assert key(fresh_start) ==
               key(Map.delete(fresh_start, :again)) <> ":again-1765837000"
    end

    test "a later review that answers no request does not wake the ended request" do
      later = %CodeReview{@failed | commit: "c0ffee2", round: 2}

      facts =
        failed_review_facts()
        |> Facts.put(%RunAgain{card: "c#1", check: CodeReviewPassed, at: "1765837000"})
        |> Facts.put(%CodeReview{@failed | round: 2, again: "1765837000"})
        |> Facts.put(%PullRequest{
          card: "c#1",
          number: 1,
          head: "c0ffee2",
          ci: "success",
          ci_commit: "c0ffee2"
        })
        |> Facts.put(later)

      assert {%{check: ReviewNotFailed, fix: :fresh_start, fingerprint: "v1:" <> _} = walk,
              _results} =
               ValidSpec.walk("c#1", facts, %{})

      refute Map.has_key?(walk, :again)
    end

    test "the marker of a review names the request it answers, and a marker with no request reads as before" do
      result = %{round: 2, blocking: [], verdict: "pass", rows: [], score: {"9", "Fine."}}

      assert [%CodeReview{again: "1765837000", round: 2, verdict: "pass"}] =
               Comment.reviews("c#1", [Comment.text(result, @head, "v1:x", "1765837000")])

      assert [%CodeReview{again: nil}] =
               Comment.reviews("c#1", [Comment.text(result, @head, "v1:x")])
    end
  end

  # conductor#473: while CI failed on two or more commits, the Fresh Start replaces the tell of red CI, so a request to
  # run CIGreen again runs the Fresh Start once more.
  test "a request to run CIGreen again after two red commits keys the Fresh Start that replaces the tell" do
    changed = %CardChanged{
      card: "c#1",
      stage: :build,
      fix: :tell_engineer,
      fingerprint: "def",
      head: "def",
      failed_commits: ["abc", "def"]
    }

    assert [%CheckRanAgain{commands: [fresh_start]}] =
             CheckRanAgain.of([changed], %{again: "100"})

    assert fresh_start.command == :fresh_start
    assert fresh_start.fingerprint == "c#1:fresh-start:def:again-100"
  end

  # conductor#473: a request that runs nothing names why.
  describe "the answer of a request" do
    test "a request for a Check after the stop of the walk names the stop" do
      facts = %{column: "Build", approved: @approved, pull_request: @red}
      request = %RunAgain{card: "c#1", check: CodeReviewPassed, at: "100"}
      {walk, results} = ValidSpec.walk("c#1", Facts.put(facts, request), %{})

      assert RunAgain.answer(request, walk, results, []) ==
               {:not_reached,
                "the walk stops at CIGreen first, so CodeReviewPassed does not run, and Conductor keeps no request"}
    end

    test "a request for the stopping Check whose fix has nothing to run names its fix" do
      request = %RunAgain{card: "c#1", check: CIGreen, at: "100"}
      walk = %{stage: :build, fix: :tell_engineer, fingerprint: nil, check: CIGreen, again: "100"}

      assert RunAgain.answer(request, walk, %{}, [
               %CheckRanAgain{card: "c#1", again: "100", commands: []}
             ]) ==
               {:not_run,
                "CIGreen gives Fail again, but its fix tell_engineer has nothing new to run on these Facts"}
    end

    test "a request for a Check that runs again and passes ran" do
      facts = %{column: "Build", approved: @approved, pull_request: @red}
      request = %RunAgain{card: "c#1", check: CIEnded, at: "100"}
      {walk, results} = ValidSpec.walk("c#1", Facts.put(facts, request), %{})

      assert RunAgain.answer(request, walk, results, []) == :ran
    end

    test "a request on a Card at Done names no stop" do
      request = %RunAgain{card: "c#1", check: CIGreen, at: "100"}

      assert RunAgain.answer(request, %{stage: :done, fix: nil, fingerprint: nil}, %{}, []) ==
               {:not_reached,
                "the walk stops at no Check, so CIGreen does not run, and Conductor keeps no request"}
    end
  end

  # The key by which ObanUniqueJob keeps `command`: the hash of its name and of the params that its module declares as
  # its input (conductor#574).
  defp key(command), do: Fingerprinter.key(command, CommandModules.inputs(command.command))
end
