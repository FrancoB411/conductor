defmodule Conductor.Core.ReasonsTest do
  @moduledoc """
  Each Command name has a Reason, one plain sentence (lib/conductor/core/reasons.ex, conductor#59). The test gives each
  Command name one Command and the Event that picks it, so a new Command fails here until it has its sentence.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandNames
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.EpicMet
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.PullRequestOpen
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Core.Reasons

  @card "conductor#1"
  @in_build %CardChanged{card: @card, stage: :build, column: "Build", head: "c0ffee1"}

  # One Command of each name, with the Event, the Role or the settings event that picks it.
  @samples %{
    start_engineer:
      {%{command: :start_engineer, card: @card},
       %BuildQueue{waiting: [@card], running: 1, limit: 3}},
    restart_engineer:
      {%{command: :restart_engineer, card: @card, model: "opus", tool: nil}, %{role: :tech_lead}},
    start_tech_lead:
      {%{command: :start_tech_lead, card: "tech-lead", fingerprint: "tech-lead:start:100"},
       %{since: "100"}},
    put_in_draft: {%{command: :put_in_draft, card: @card}, %{role: :tech_lead}},
    link_blocker:
      {%{command: :link_blocker, card: @card, blocker: "app-template#35"}, %{role: :tech_lead}},
    unlink_blocker:
      {%{command: :unlink_blocker, card: @card, blocker: "app-template#35"}, %{role: :tech_lead}},
    move_into_build:
      {%{command: :move_into_build, card: @card},
       %{role: :tech_lead, line: "move #{@card} into Build"}},
    approve_merge:
      {%{command: :approve_merge, card: @card, line: "merge #{@card}"},
       %{role: :tech_lead, line: "merge #{@card}"}},
    restart_tech_lead:
      {%{command: :restart_tech_lead, card: "tech-lead", handoff: nil}, %{role: :tech_lead}},
    tell_tech_lead:
      {%{command: :tell_tech_lead, card: "tech-lead", fingerprint: "v1:ab", count: 2},
       %{fingerprint: "v1:ab", count: 2, text: "two items", at: "2026-12-05 3:00 PM EST"}},
    write_settings:
      {%{command: :write_settings, card: "dendral-tech-lead"}, %{event: "grant-12-start"}},
    merge_pull_request:
      {%{command: :merge_pull_request, card: @card, head: "c0ffee1"},
       %{@in_build | stage: :review}},
    move_card:
      {%{command: :move_card, card: @card, column: "Review"}, %{@in_build | stage: :review}},
    tell_engineer: {%{command: :tell_engineer, card: @card, commit: "c0ffee1"}, @in_build},
    fresh_start: {%{command: :fresh_start, card: @card, review: "c0ffee1"}, @in_build},
    review_code: {%{command: :review_code, card: @card, head: "c0ffee1"}, @in_build},
    find_shortcuts: {%{command: :find_shortcuts, card: @card, head: "c0ffee1"}, @in_build},
    update_branch:
      {%{command: :update_branch, card: @card, head: "c0ffee1", master: "d8074a4c"}, @in_build},
    notify_engineer:
      {%{command: :notify_engineer, card: @card, input: "comment"},
       %{card: @card, key: "k", input: "comment", detail: "The Owner asks for a test.\nMore."}},
    report_change:
      {%{command: :report_change, card: @card},
       %InputChanged{card: @card, key: "story@1/abc", text: "x"}},
    post_checks:
      {%{command: :post_checks, card: @card, head: "c0ffee1", checks: [%{}, %{}]},
       %{card: @card, head: "c0ffee1", checks: [], hash: "h"}},
    redraw_roadmap: {%{command: :redraw_roadmap, card: "roadmap"}, %{dependencies: %{}}},
    report_delay:
      {%{command: :report_delay, card: @card},
       %StopChanged{
         card: @card,
         stop: 1,
         change: :delayed,
         comment: "CI is slow. More."
       }},
    stop_engineer:
      {%{command: :stop_engineer, card: @card},
       %WorkEnded{card: @card, why: :done, engineer?: true}},
    close_epic:
      {%{command: :close_epic, card: @card, epic: "conductor#9", head: "c0ffee1"},
       %EpicMet{card: @card, epic: "conductor#9", head: "c0ffee1"}}
  }

  # One plain sentence: a capital first, at most 200 characters, no newline, a period last.
  defp sentence?(reason), do: reason =~ ~r/\A[A-Z][^\n]{0,198}\.\z/

  test "each Command name has a sample here, and its Reason is one plain sentence" do
    assert Enum.sort(Map.keys(@samples)) == Enum.sort(CommandNames.all())

    for {name, {command, event}} <- @samples do
      reason = Reasons.of(command, event)
      assert sentence?(reason), "#{name}: #{inspect(reason)}"
      refute reason =~ "no Reason", "#{name}: #{inspect(reason)}"
    end
  end

  test "the Reason names the fields of the Command and its Event" do
    assert Reasons.of(%{command: :move_card, column: "Review"}, %{@in_build | stage: :review}) ==
             "Moved from Build to Review: each Check of BuildToReview passed on commit c0ffee1."

    assert Reasons.of(%{command: :move_card, column: "Done"}, %{@in_build | column: "Review"}) ==
             "Moved from Review to Done: the pull request is merged."

    assert Reasons.of(%{command: :move_card, column: "Review"}, %{@in_build | column: "Draft"}) ==
             "Moved from Draft to Review: each Check from Draft to Review passed on commit c0ffee1."

    assert Reasons.of(%{command: :start_engineer}, %{role: :owner}) ==
             "Started the Engineer: the Owner asked through the API."

    assert Reasons.of(%{command: :start_engineer}, %BuildQueue{
             waiting: [@card],
             running: 1,
             limit: 3
           }) ==
             "Started the Engineer: the Card was the top Card in Build that waited, and 1 of the limit of 3 " <>
               "Engineers ran."

    assert Reasons.of(%{command: :fresh_start}, %{@in_build | failed_commits: ["a1", "b2"]}) ==
             "Gave the Engineer a Fresh Start: CI failed on 2 commits, the newest b2."

    assert Reasons.of(%{command: :restart_engineer}, %StopChanged{
             card: @card,
             stop: 42,
             change: :shown,
             cause: "logged-out",
             ender: "conductor"
           }) ==
             "Restarted the Engineer: its session lost the Claude login, so Conductor wrote the login again " <>
               "and restarted it once."

    assert Reasons.of(%{command: :stop_engineer}, %{card: @card, ended: "end-1"}) ==
             "Removed the Building label: the Engineer session ended while the work goes on."

    assert Reasons.of(%{command: :write_settings, card: "a"}, %{event: "session-start-100"}) ==
             "Wrote the tool settings of a: a session of the Account started."

    assert Reasons.of(%{command: :move_into_build}, %{
             role: :tech_lead,
             line: "move a#1 into Build"
           }) ==
             ~s(Moved into Build: the TechLead spent the Owner's grant "move a#1 into Build".)

    assert Reasons.of(%{command: :move_into_build}, %{role: :owner, line: nil}) ==
             "Moved into Build: the Owner asked through the API."

    assert Reasons.of(%{command: :approve_merge}, %{role: :tech_lead, line: "merge a#1"}) ==
             ~s(Approved the merge: the TechLead spent the Owner's grant "merge a#1".)

    assert Reasons.of(%{command: :approve_merge}, %{role: :owner, line: nil}) ==
             "Approved the merge: the Owner asked through the API."

    assert Reasons.again(%{command: :review_code}) ==
             "Ran review_code again: the Owner or the TechLead asked to run its Check again."
  end

  test "a missing field gives a plain fallback in the sentence" do
    assert Reasons.of(%{command: :move_card, column: "Review"}, %{@in_build | head: nil}) ==
             "Moved from Build to Review: each Check of BuildToReview passed."

    assert Reasons.of(%{command: :start_engineer}, %{role: :engineer}) ==
             "Started the Engineer: the engineer asked through the API."

    assert Reasons.of(%{command: :write_settings, card: "a"}, %{event: "grant-12-x-y"}) ==
             "Wrote the tool settings of a: grant 12-x-y changed."

    assert Reasons.of(%{command: :write_settings, card: "a"}, %{event: "reload"}) ==
             "Wrote the tool settings of a: reload."

    assert Reasons.of(%{command: :post_checks}, %{again: 1}) ==
             "Ran post_checks: Conductor has no Reason for it yet."
  end

  test "a long or many-line detail still gives one sentence of at most 200 characters" do
    detail = String.duplicate("word ", 100) <> "\nsecond line"
    reason = Reasons.of(%{command: :notify_engineer, input: "comment"}, %{detail: detail})
    assert sentence?(reason)
  end

  # Text with words, newlines, blank lines and HTML comments, closed or not, such as the marker of Conductor's comments.
  defp text_with_comments do
    piece =
      one_of([
        string(:printable, max_length: 30),
        member_of(["<!-- from=conductor -->", "<!--", "-->", "<!", "--", "\n", "\n\n", ". "])
      ])

    map(list_of(piece, max_length: 12), &Enum.join/1)
  end

  # Each field of an Event that holds text from outside Conductor.
  @text_fields [:comment, :detail, :reason, :line, :event]

  property "no Reason holds an HTML comment, and each Reason is one line that ends with a period" do
    check all(text <- text_with_comments(), max_runs: 300) do
      for {name, {command, event}} <- @samples do
        event =
          Enum.reduce(@text_fields, event, fn field, event ->
            if Map.has_key?(event, field), do: Map.put(event, field, text), else: event
          end)

        reason = Reasons.of(command, event)
        refute reason =~ "<!--", "#{name}: #{inspect(reason)}"
        refute reason =~ "\n", "#{name}: #{inspect(reason)}"
        assert String.length(reason) <= 200, "#{name}: #{inspect(reason)}"
        assert String.ends_with?(reason, "."), "#{name}: #{inspect(reason)}"
      end
    end
  end

  test "the email that the TechLead does not answer says so (conductor#782)" do
    event = %StopChanged{card: "tech-lead", stop: nil, change: :not_acknowledged, comment: "1. a"}

    assert Reasons.of(%{command: :report_delay, card: "tech-lead"}, event) ==
             "Alerted the Owner: the TechLead did not read its to-do list in time."
  end

  describe "the Reason of a move back" do
    test "a failed code review names the earlier Stage and the blocking rows" do
      facts = %{
        code_review: %CodeReview{
          card: @card,
          commit: "c0ffee1",
          round: 1,
          verdict: "fail",
          blocking: ["DOD 2", "SCENARIO 1"]
        }
      }

      assert Reasons.moved_back(%{stage: :build, check: ReviewNotFailed}, facts) ==
               "Moved back to Build: the code review failed on rows DOD 2 and SCENARIO 1."

      three = put_in(facts.code_review.blocking, ["DOD 1", "DOD 2", "RULE x"])

      assert Reasons.moved_back(%{stage: :build, check: ReviewNotFailed}, three) ==
               "Moved back to Build: the code review failed on rows DOD 1, DOD 2 and RULE x."
    end

    test "red CI, a closed pull request, a branch behind master, and any other Check" do
      facts = %{pull_request: %PullRequest{card: @card, head: "c0ffee1"}}

      assert Reasons.moved_back(%{stage: :build, check: CIGreen}, facts) ==
               "Moved back to Build: CI failed on commit c0ffee1."

      assert Reasons.moved_back(%{stage: :build, check: PullRequestOpen}, facts) ==
               "Moved back to Build: the pull request is not open."

      assert Reasons.moved_back(%{stage: :build, check: MasterCurrent}, facts) ==
               "Moved back to Build: the branch at commit c0ffee1 is behind master."

      assert Reasons.moved_back(%{stage: :draft, check: SpecValid}, facts) ==
               "Moved back to Draft: SpecValid gave Fail."

      assert Reasons.moved_back(%{stage: :build, check: CIGreen}, %{}) ==
               "Moved back to Build: CI failed on commit none."

      assert Reasons.moved_back(%{stage: :build, check: ReviewNotFailed}, %{}) ==
               "Moved back to Build: the code review failed."
    end
  end
end
