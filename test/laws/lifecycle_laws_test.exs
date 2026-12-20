defmodule Conductor.Laws.LifecycleLawsTest do
  @moduledoc """
  The laws of the walk after a merge (conductor#514; guides/architecture/card-lifecycle.md, "A merged pull request ends
  the walk"), as properties over the Card states that the generators of conductor#408 make:

  - `MergedCardEndsItsEngineer`: once `DraftToBuild` passes, the walk of a merged Card gives Done with no fix, so its
    work is over (`Conductor.Core.Work.over/2`), and Conductor ends its Engineer at the merge.
  - `ShippedOnlyWarns`: in the Expand step of the Check `Shipped`, its result never keeps a Card out of Done. The walk of
    a merged Card is the same whatever the statuses of its merge commit are, and no walk stops at `Shipped`. Its Fail
    gives only the post of its result and one warning on the Card.
  - `BehindBranchReachesMasterCurrent` (conductor#516; card-lifecycle.md, `RequiredChecksReported`): a branch behind
    master never waits on a required job that only master's CI files name. `RequiredChecksReported` passes it, and a
    green branch then stops the walk at `MasterCurrent`, whose fix is `update_branch`. A branch whose own CI did not
    end still waits at `CIEnded`, and the same branch, current with master, still waits on that job. Since conductor#548
    the green branch gets no update from its own Event: its stop at `MasterCurrent` has no fingerprint, so
    `CommandPicker.update/1` picks nothing, and only the merge queue of the Build queue pass updates it in its turn.
    A request to run `MasterCurrent` again still updates it at once.
  - `ApprovalDecidesMovedIntoBuild` (conductor#560; docs/laws/core.md, Law 1.4.5): `Conductor.Core.Approval` alone
    decides that the Owner moved a Card out of Draft, by one rule, and `MovedIntoBuild` passes exactly on that approval.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Approval
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.ChecksRan
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.Checks.Shipped
  alias Conductor.Core.Work
  alias Conductor.LawCases
  alias Conductor.Test.CoreGenerators

  #   Rule: A merged Card ends its Engineer
  #     Given any Card state whose pull request is merged
  #     When the walk passes DraftToBuild
  #     Then the Card is Done with no fix, and its work is over
  property "MergedCardEndsItsEngineer: a merged Card past DraftToBuild is Done, and its work is over" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            merge <- CoreGenerators.merge_fields(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      facts = merged(facts, merge)
      {walk, _results} = Lifecycle.walk(card, facts, saved)

      if walk.stage != :draft do
        assert %{stage: :done, fix: nil} = walk
        assert Work.over(facts, walk) == :done
      end
    end
  end

  #   Rule: Shipped only warns in the Expand step
  #     Given any Card state whose pull request is merged, with any statuses on its merge commit
  #     When the walk runs Shipped
  #     Then the walk is the one of a Card with no smoke test, and no walk stops at Shipped
  property "ShippedOnlyWarns: the statuses of the merge commit never change the walk of a Card" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            merge <- CoreGenerators.merge_fields(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      {walk, results} = Lifecycle.walk(card, facts, saved)
      refute match?(%{check: Shipped}, walk), "the walk stopped at Shipped: #{inspect(walk)}"

      if facts[:pull_request] && facts.pull_request.merged do
        {red, red_results} = Lifecycle.walk(card, merged(facts, merge), saved)
        {plain, _results} = Lifecycle.walk(card, Map.delete(facts, :smoke), saved)

        assert red == plain
        assert walk == plain

        if red.stage == :done,
          do: assert(Lifecycle.shipped(facts, results) in [:pass, :fail, :wait]),
          else: assert(red_results[Shipped] == saved[Shipped])
      end
    end
  end

  #   Rule: A failed Shipped gives only a warning
  #     Given any merged Card state whose Shipped fails on its merge commit
  #     When the CommandPicker picks the Commands of the Checks it ran
  #     Then it posts the result and writes one warning on the Card, and picks no other Command
  property "ShippedOnlyWarns: a failed Shipped posts its result and one warning, and nothing else" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            failed <- member_of([[], ["verify-app"]]),
            max_runs: LawCases.max_runs(1_000)
          ) do
      red = %{merge_commit: "merge-1", merge_ci: "failure", merge_failed: failed}

      facts =
        facts
        |> merged(red)
        |> Facts.put(%Conductor.Core.Facts.Card{card: card, body: smoke_text()})

      {walk, results} = Lifecycle.walk(card, facts, saved)

      if walk.stage == :done do
        assert Lifecycle.shipped(facts, results) == :fail

        assert [%ChecksRan{warning: warning} = event] =
                 Events.of_checks(card, {%{}, %{}}, {facts, results})

        assert warning =~ "merge-1"
        for name <- failed, do: assert(warning =~ name)

        assert [:post_checks, :report_change] ==
                 for(command <- CommandPicker.post(event), do: command.command)
      end
    end
  end

  #   Rule: A branch behind master lacks a new required job
  #     Given any Card state whose open pull request is behind master, and lacks one required job on its head
  #     When the walk runs RequiredChecksReported
  #     Then it passes, and the walk stops at MasterCurrent with the fix update_branch once the branch's CI is green,
  #     and at CIEnded while it runs
  #     And the green branch gets no update from its own Event (conductor#548)
  property "BehindBranchReachesMasterCurrent: a branch behind master never waits on a job of master's CI files" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            head <- member_of(["a1b2c3d", "0f9e8d7"]),
            ci <- member_of(["success", "pending", nil]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      behind = lacks_a_job(facts, {head, ci}, "9999999")
      {walk, results} = Lifecycle.walk(card, behind, saved)
      ran = Lifecycle.ran(behind, results)

      refute match?(%{check: RequiredChecksReported}, walk), inspect(walk)

      if List.keymember?(ran, RequiredChecksReported, 0) do
        assert {RequiredChecksReported, :pass} in ran

        if ci == "success" do
          assert %{stage: :build, check: MasterCurrent, fix: :update_branch} = walk

          # With no request to run MasterCurrent again, the Card's own Event updates no branch (conductor#548). A
          # request to run it again still updates the branch at once (conductor#204).
          if Map.has_key?(walk, :again),
            do: assert([%{command: :update_branch}] = own_updates(card, walk, head)),
            else: assert(own_updates(card, walk, head) == [], inspect(walk))

          again = Facts.put(behind, %RunAgain{card: card, check: MasterCurrent, at: "1766070000"})
          {walk_again, _results} = Lifecycle.walk(card, again, saved)

          if match?(%{check: MasterCurrent}, walk_again),
            do: assert([%{command: :update_branch}] = own_updates(card, walk_again, head))
        else
          assert %{stage: :build, check: CIEnded, fix: nil} = walk
        end
      end

      # The same branch, current with master, waits on the job: only the update to master ends that wait.
      current = lacks_a_job(facts, {head, ci}, nil)
      {walk, results} = Lifecycle.walk(card, current, saved)

      refute {RequiredChecksReported, :pass} in Lifecycle.ran(current, results)
      refute match?(%{check: MasterCurrent}, walk), inspect(walk)
    end
  end

  # The Commands of the update of a branch that the Card's own Event of `walk` gives: `CommandPicker.update/1` of the
  # `CardChanged` that the EventBus hands it.
  defp own_updates(card, walk, head),
    do:
      CommandPicker.update(%CardChanged{
        card: card,
        stage: walk.stage,
        fix: walk.fix,
        fingerprint: walk.fingerprint,
        head: head
      })

  # `facts` with an open pull request whose CI on `head` is `ci`, `behind` master or not, and whose required checks of
  # `head` name a job that never reported, as when master's CI files add a job after the branch's base.
  #   Rule: One rule decides the Owner's approval (conductor#560; docs/laws/core.md, Law 1.4.5)
  #     Given any Card state, and any Column Fact after it
  #     When the StateKeeper puts the Fact
  #     Then the Card holds the approval if and only if its column is after Draft and Conductor read its text,
  #     MovedIntoBuild passes if and only if the approval exists, and a Card in Draft or off the Board stays in Draft
  property "ApprovalDecidesMovedIntoBuild: MovedIntoBuild passes exactly when the one rule of Approval approves" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            column <- CoreGenerators.column(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      facts = Facts.put(facts, column)
      approved? = Map.has_key?(facts, :approved)
      after_draft? = column.column not in [nil, "Draft"]

      assert approved? == (after_draft? and match?(%Card{}, facts[:card]))
      assert MovedIntoBuild.check(facts) == if(approved?, do: :pass, else: :fail)

      {walk, _results} = Lifecycle.walk(card, facts, saved)
      if not after_draft?, do: assert(%{stage: :draft, check: MovedIntoBuild} = walk)

      # The restore of a saved row with no column, as the migration of conductor#79 leaves it, holds no approval.
      refute Map.has_key?(Approval.approve(Map.delete(facts, :column)), :approved)
    end
  end

  # conductor#574: the walk decides whether a fix runs, and never its key: the CommandPicker gives the fix every input,
  # and ObanUniqueJob keys it by them. A request to run CodeReviewPassed again stops the walk at ReviewNotFailed and
  # runs the review, so its fingerprint is that of ReviewNotFailed (`ReviewAgain.stop/2`).
  #   Rule: A fix Command runs once for each new input (its fingerprint)
  #     Given any Card state
  #     When the walk stops at a Check with a fix
  #     Then the fingerprint of the fix is nil, or the fingerprint of the Check where the walk stopped
  property "WalkGivesNoFixKey: the fingerprint of a fix is nil or that of the Check where the walk stopped" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      {walk, _results} = Lifecycle.walk(card, facts, saved)

      stopped =
        for check <- [walk[:check], ReviewNotFailed],
            check != nil,
            do: Fingerprinter.fingerprint(check, facts)

      assert walk.fingerprint == nil or walk.fingerprint in stopped
    end
  end

  defp lacks_a_job(facts, {head, ci}, behind) do
    pull_request =
      facts[:pull_request] ||
        %Conductor.Core.Facts.PullRequest{card: CoreGenerators.card(), number: 1}

    facts
    |> Facts.put(
      struct!(pull_request,
        number: pull_request.number || 1,
        head: head,
        ci: ci,
        ci_commit: head,
        merged: false,
        behind: behind
      )
    )
    |> Facts.put(%Conductor.Core.Facts.RequiredChecks{
      card: CoreGenerators.card(),
      commit: head,
      required: ["PR QA / test (pull_request)", "PR QA / new-job (pull_request)"],
      reported: ["PR QA / test (pull_request)"]
    })
  end

  # `facts` with a merged pull request, with the merge commit and its statuses of `merge`; a Card with no pull request
  # gets one.
  defp merged(facts, merge) do
    pull_request =
      facts[:pull_request] ||
        %Conductor.Core.Facts.PullRequest{card: CoreGenerators.card(), number: 1}

    Facts.put(facts, struct!(pull_request, Map.put(merge, :merged, true)))
  end

  defp smoke_text,
    do: Conductor.Test.CardText.valid(put: %{"Success Criteria" => "- It runs live. Test: smoke"})
end
