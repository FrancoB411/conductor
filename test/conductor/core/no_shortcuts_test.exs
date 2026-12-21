defmodule Conductor.Core.NoShortcutsTest do
  @moduledoc """
  The Check NoShortcuts, its place in ReviewToDone, and the fingerprint of its search (dendral/conductor#198;
  lib/conductor/core/lifecycle/checks/no_shortcuts.ex). Unit level: pure functions of Facts.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.Shortcuts
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.ValidSpec
  alias Conductor.Runtime.CommandModules

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  @tag_ "conductor/sc-0f9566ea"
  @green %PullRequest{
    card: "c#1",
    number: 1,
    head: "c0ffee1",
    ci: "success",
    ci_commit: "c0ffee1"
  }
  @listed %Shortcuts{card: "c#1", listed: [@tag_]}

  # The Facts of a reversible Card in Review, with green CI on c0ffee1, and `shortcuts`.
  defp facts(shortcuts),
    do: %{
      column: "Review",
      approved: @approved,
      card: %Card{card: "c#1"},
      pull_request: @green,
      shortcuts: shortcuts
    }

  defp search(commit, listed, stays), do: %{commit: commit, listed: listed, stays: stays}

  defp walk(facts), do: "c#1" |> ValidSpec.walk(facts, %{}) |> elem(0)

  # The searches that the Card's own Event picks from the walk of `facts` (conductor#574).
  defp searches(facts) do
    for %CardChanged{} = event <- Events.of_update("c#1", %{}, facts, nil, walk(facts)),
        %{command: :find_shortcuts} = command <- CommandPicker.pick(event),
        do: command
  end

  describe "check/1" do
    test "a Card that lists no tag passes, and so does one with no Shortcuts Fact" do
      assert NoShortcuts.check(facts(%Shortcuts{card: "c#1"})) == :pass
      assert NoShortcuts.check(Map.delete(facts(@listed), :shortcuts)) == :pass
    end

    test "a search of the newest commit for the listed tags that found none passes" do
      assert NoShortcuts.check(facts(%{@listed | search: search("c0ffee1", [@tag_], [])})) ==
               :pass
    end

    test "a tag that stays on a search of the newest commit and list gives Fail" do
      assert NoShortcuts.check(facts(%{@listed | search: search("c0ffee1", [@tag_], [@tag_])})) ==
               :fail
    end

    # conductor#470: the search is outside work, so the Check waits on it, and Conductor posts no red status.
    test "a search of an older commit or of another list, and no search give Wait" do
      for search <- [search("0ld", [@tag_], []), search("c0ffee1", [], []), nil] do
        assert NoShortcuts.check(facts(%{@listed | search: search})) == :wait
      end
    end

    test "it reads the listed tags and the pull request, waits on its search, and names it as its fix" do
      assert NoShortcuts.facts() == [:shortcuts, :pull_request]
      assert NoShortcuts.outside_work?()
      assert NoShortcuts.fix() == :find_shortcuts
    end
  end

  test "the Facts keep a Shortcuts Fact only when it lists a tag or names a search, so a dropped list drops the key" do
    facts = Facts.put(%{}, @listed)
    assert facts.shortcuts == @listed

    searched = %Shortcuts{card: "c#1", search: search("c0ffee1", [@tag_], [])}
    assert Facts.put(facts, searched).shortcuts == searched

    refute Map.has_key?(Facts.put(facts, %Shortcuts{card: "c#1"}), :shortcuts)
  end

  describe "the walk of BuildToReview (conductor#630)" do
    test "a Card that lists no tag goes on to the code review, with no search" do
      facts = facts(%Shortcuts{card: "c#1"})

      assert walk(facts) ==
               %{
                 stage: :build,
                 fix: :review_code,
                 fingerprint: Fingerprinter.fingerprint(CodeReviewPassed, facts),
                 check: CodeReviewPassed
               }

      assert searches(facts) == []
    end

    test "a listed tag with no search stops the walk at NoShortcuts, whose search names the commit and the list" do
      assert walk(facts(@listed)) ==
               %{
                 stage: :build,
                 fix: :find_shortcuts,
                 fingerprint: Fingerprinter.fingerprint(NoShortcuts, facts(@listed)),
                 check: NoShortcuts
               }

      assert [%{head: "c0ffee1", listed: [@tag_], fix: true}] = searches(facts(@listed))
    end

    test "after the search of the commit and the list, the walk picks no second search, whatever it found" do
      stays = facts(%{@listed | search: search("c0ffee1", [@tag_], [@tag_])})

      assert walk(stays) == %{
               stage: :build,
               fix: :find_shortcuts,
               fingerprint: nil,
               check: NoShortcuts
             }

      # The same Facts walked again give the same result: the CommandPicker picks the search once.
      assert walk(stays) == walk(stays)
      event = %CardChanged{card: "c#1", stage: :build, fix: :find_shortcuts, head: "c0ffee1"}
      assert CommandPicker.pick(event) == []

      # A new commit, or a new list, gives a search with a new key, so it runs (conductor#574).
      newer = %{stays | pull_request: %{@green | head: "c0ffee2", ci_commit: "c0ffee2"}}
      assert [%{head: "c0ffee2", listed: [@tag_]} = newer_search] = searches(newer)

      more = %{stays | shortcuts: %{stays.shortcuts | listed: [@tag_, "harness/sc-0000000a"]}}

      assert [%{head: "c0ffee1", listed: [@tag_, "harness/sc-0000000a"]} = more_search] =
               searches(more)

      refute key(newer_search) == key(more_search)
    end
  end

  describe "the CommandPicker" do
    test "picks the search of a Card in Build, with the newest commit and the listed tags (conductor#630)" do
      event = %CardChanged{
        card: "c#1",
        stage: :build,
        fix: :find_shortcuts,
        fingerprint: "v1:no-shortcuts",
        head: "c0ffee1",
        listed: [@tag_]
      }

      assert CommandPicker.pick(event) == [
               %{
                 command: :find_shortcuts,
                 card: "c#1",
                 fingerprint: "v1:no-shortcuts",
                 head: "c0ffee1",
                 listed: [@tag_],
                 fix: true
               }
             ]

      # Not for a Card in Review: NoShortcuts stops a Card only in Build.
      assert CommandPicker.pick(%{event | stage: :review}) == []
    end
  end

  # The key by which ObanUniqueJob keeps `command`: the hash of its name and of the params that its module declares as
  # its input (conductor#574).
  defp key(command), do: Fingerprinter.key(command, CommandModules.inputs(command.command))
end
