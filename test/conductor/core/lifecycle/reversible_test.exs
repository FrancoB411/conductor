defmodule Conductor.Core.Lifecycle.ReversibleTest do
  @moduledoc """
  Conductor never merges an Irreversible Card before the Owner's grant of its merge (ADR 0024 item 3; guides/
  architecture/card-lifecycle.md, "The Owner's Two Approvals"; conductor#408, conductor#652). The Check `Reversible` keeps the rule
  (lib/conductor/core/lifecycle/checks/reversible.ex); `merge_gate_test.exs` checks it for any Facts.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Approval
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.ValidSpec

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  @irreversible "change/irreversible"
  @open %PullRequest{card: "c#1", number: 1, head: "abc", ci: "success", ci_commit: "abc"}

  # Docs/laws/core.md, Law 1.4.4: the whole input of the Check, one case each.
  test "Reversible waits with no Card Fact and on the Irreversible label, and passes any other Card" do
    assert Reversible.check(%{pull_request: @open}) == :wait

    assert Reversible.check(%{
             card: %Card{card: "c#1", labels: [@irreversible]},
             pull_request: @open
           }) == :wait

    assert Reversible.check(%{
             card: %Card{card: "c#1", labels: ["Building", @irreversible]},
             pull_request: @open
           }) ==
             :wait

    assert Reversible.check(%{card: %Card{card: "c#1", labels: []}, pull_request: @open}) == :pass

    assert Reversible.check(%{
             card: %Card{card: "c#1", labels: ["Building"]},
             pull_request: @open
           }) == :pass

    # Only the full scoped name counts: Reversible and Card.irreversible?/1 read the same label.
    assert Reversible.check(%{
             card: %Card{card: "c#1", labels: ["irreversible"]},
             pull_request: @open
           }) == :pass

    assert Card.irreversible?([@irreversible])
  end

  test "the Owner's merge passes Reversible, so the Card is Done" do
    merged = %{@open | merged: true}

    assert Reversible.check(%{
             card: %Card{card: "c#1", labels: [@irreversible]},
             pull_request: merged
           }) == :pass
  end

  test "the Owner's grant of the merge passes Reversible on an Irreversible Card (conductor#652)" do
    irreversible = %Card{card: "c#1", labels: [@irreversible]}
    granted = %{key: "approved:1", story: "s", irreversible: true, named: [], merge: true}

    assert Reversible.check(%{card: irreversible, approved: granted, pull_request: @open}) ==
             :pass

    assert Reversible.check(%{
             card: irreversible,
             approved: Map.delete(granted, :merge),
             pull_request: @open
           }) == :wait
  end

  # conductor#759: once Irreversible, the Owner approves the merge, whoever takes the label off.
  test "a Card whose Irreversible label went off waits on the Owner's grant of its merge" do
    off = %{card: %Card{card: "c#1", labels: []}, irreversible: true, pull_request: @open}
    granted = %{key: "approved:1", story: "s", irreversible: false, named: [], merge: true}

    assert Reversible.check(off) == :wait
    assert Reversible.check(Map.put(off, :approved, Map.delete(granted, :merge))) == :wait
    assert Reversible.check(Map.put(off, :approved, granted)) == :pass
    assert Reversible.check(%{off | pull_request: %{@open | merged: true}}) == :pass
  end

  # Any order of label changes that holds the label once, whichever account made them (conductor#759).
  property "no order of label changes with the Irreversible label once passes Reversible without a grant" do
    label = member_of([@irreversible, "Building", "change/reversible", "irreversible"])

    check all(
            before <- list_of(label, max_length: 5),
            later <- list_of(label, max_length: 5),
            by <- member_of(["conductor", "the-owner"]),
            now <- member_of([[], ["Building"], [@irreversible]])
          ) do
      history = for name <- before ++ [@irreversible | later], do: %{by: by, label: name}

      facts =
        %{column: "Build", pull_request: @open}
        |> Facts.put(%Card{card: "c#1", labels: now})
        |> Facts.put(Approval.marker("c#1", [], history))

      assert Reversible.check(facts) == :wait
    end
  end

  test "an Irreversible Card whose every other Check passes stops at Reversible, with no merge" do
    facts = %{
      column: "Review",
      approved: @approved,
      card: %Card{card: "c#1", labels: [@irreversible]},
      pull_request: @open,
      required_checks: %RequiredChecks{
        card: "c#1",
        commit: "abc",
        required: ["ci"],
        reported: ["ci"]
      },
      code_review: %CodeReview{card: "c#1", commit: "abc", round: 1, verdict: "pass"}
    }

    # It waits in Build, before MasterCurrent, so the merge queue never updates its branch (conductor#652).
    {walk, _results} = ValidSpec.walk("c#1", facts, %{})
    assert walk == %{stage: :build, fix: nil, fingerprint: nil, check: Reversible}

    # The Owner's grant of the merge gives the merge, as for a reversible Card.
    granted = %{key: "approved:1", story: "s", irreversible: true, named: [], merge: true}
    {walk, _results} = ValidSpec.walk("c#1", %{facts | approved: granted}, %{})
    assert %{stage: :review, fix: :merge_pull_request} = walk

    # The same Card with no Irreversible label gets the merge.
    {walk, _results} =
      ValidSpec.walk("c#1", %{facts | card: %Card{card: "c#1", labels: ["Building"]}}, %{})

    assert %{stage: :review, fix: :merge_pull_request} = walk
  end
end
