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
    A request to run `MasterCurrent` again still updates it at once. Since conductor#630 the green branch reaches
    `MasterCurrent` only once `NoShortcuts` and `CodeReviewPassed` passed. Since conductor#777 a green branch behind master
    stops at `MasterCurrent`, unless it may merge without a second CI run (`second_ci` false): then it reaches the merge
    (test/laws/merge_without_second_ci_test.exs says when).
  - `ReviewBeforeBranchUpdate` (conductor#630; card-lifecycle.md, `BuildToReview`): the code review runs after the
    first green CI and before the branch update. A green branch behind master gets its update, or its merge without a
    second CI run (conductor#777), only after its review passed. The walk of a green branch behind master stops at `MasterCurrent`,
    whose fix updates the branch, only when the code review passed its newest commit; while no review of that commit
    exists, the walk stops in Build at `NoShortcuts` or at `CodeReviewPassed`, whose fix runs the review.
  - `NoUpdateWhileOwnerWaits` (conductor#652; card-lifecycle.md, "The Owner's Two Approvals"): no branch update for a
    Card that waits on the Owner. `Reversible` comes right before `MasterCurrent`, so an Irreversible Card with no grant
    of its merge never stops at `MasterCurrent`, and no Command updates the branch of a Card whose walk stops at
    `Reversible`: neither the Card's own Event nor the merge queue. After the grant, the walk goes on as the walk of the
    same Card with no Irreversible label.
  - `NoMergeAheadOfAComment` (conductor#696; card-lifecycle.md, `CommentAnswered`): while a running Engineer has not
    answered a Comment of a person, no walk of the open pull request reaches `Reversible`, `MasterCurrent` or the merge,
    and the merge queue neither holds the Card nor updates its branch. A Card whose Engineer does not run walks as the
    same Card with no Comment.
  - `ApprovalDecidesMovedIntoBuild` (conductor#560; docs/laws/core.md, Law 1.4.5): `Conductor.Core.Approval` alone
    decides that the Owner moved a Card out of Draft, by one rule, and `MovedIntoBuild` passes exactly on that approval.
  - `DraftEndsTheApproval` (conductor#740; docs/laws/core.md, Law 5.2.7): an approval ends at each move to Draft, also
    over a restart. No Irreversible Card passes `Reversible` without a grant of its merge that is newer than its last
    move to Draft, with a restart at any step, and whether or not Conductor read the Card in Draft. A grant with no
    later move of the Owner still counts after a restart.
  - `OnceIrreversibleTheOwnerApproves` (conductor#759; docs/laws/core.md, Law 5.2.8): once Irreversible, the Owner
    approves the merge. No order of label changes, by any account, makes `Reversible` pass a Card that had the label
    once and has no grant of its merge, with a restart or a move at any step. A Card that never had the label passes. The
    walk of a Card whose label went off is the walk of the same Card with the label.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Approval
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.ChecksRan
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Facts.Unanswered
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.Checks.Shipped
  alias Conductor.Core.Lifecycle.CheckTemplate
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone
  alias Conductor.Core.Work
  alias Conductor.LawCases
  alias Conductor.Test.CoreGenerators

  # A Card text that passes SpecValid, so the walk goes past DraftToBuild.
  @valid_text Conductor.Test.CardText.valid()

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
  #     And a branch that needs no second CI run never stops at MasterCurrent (conductor#777)
  property "BehindBranchReachesMasterCurrent: a branch behind master never waits on a job of master's CI files" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            head <- member_of(["a1b2c3d", "0f9e8d7"]),
            ci <- member_of(["success", "pending", nil]),
            second_ci <- member_of([true, true, false]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      behind = facts |> lacks_a_job({head, ci}, "9999999") |> second_ci(second_ci)
      {walk, results} = Lifecycle.walk(card, behind, saved)
      ran = Lifecycle.ran(behind, results)

      refute match?(%{check: RequiredChecksReported}, walk), inspect(walk)

      if List.keymember?(ran, RequiredChecksReported, 0) do
        assert {RequiredChecksReported, :pass} in ran

        # A green branch reaches MasterCurrent only after its review (conductor#630): `ReviewBeforeBranchUpdate`.
        case {ci, second_ci} do
          {"success", true} ->
            assert %{stage: :build, check: check} = walk

            assert check in [NoShortcuts, CodeReviewPassed, Reversible, MasterCurrent],
                   inspect(walk)

          {"success", false} ->
            assert walk.check in [NoShortcuts, CodeReviewPassed, Reversible] or
                     match?(%{stage: :review, fix: :merge_pull_request}, walk),
                   inspect(walk)

          _ci_did_not_end ->
            assert %{stage: :build, check: CIEnded, fix: nil} = walk
        end

        if match?(%{check: MasterCurrent}, walk) do
          assert %{fix: :update_branch} = walk

          # With no request to run MasterCurrent again, the Card's own Event updates no branch (conductor#548). A
          # request to run it again still updates the branch at once (conductor#204).
          if Map.has_key?(walk, :again),
            do: assert([%{command: :update_branch}] = own_updates(card, walk, head)),
            else: assert(own_updates(card, walk, head) == [], inspect(walk))

          again = Facts.put(behind, %RunAgain{card: card, check: MasterCurrent, at: "1766070000"})
          {walk_again, _results} = Lifecycle.walk(card, again, saved)

          if match?(%{check: MasterCurrent}, walk_again),
            do: assert([%{command: :update_branch}] = own_updates(card, walk_again, head))
        end
      end

      # The same branch, current with master, waits on the job: only the update to master ends that wait.
      current = lacks_a_job(facts, {head, ci}, nil)
      {walk, results} = Lifecycle.walk(card, current, saved)

      refute {RequiredChecksReported, :pass} in Lifecycle.ran(current, results)
      refute match?(%{check: MasterCurrent}, walk), inspect(walk)
    end
  end

  #   Rule: The code review runs after the first green CI and before the branch update (conductor#630)
  #     Given any Card state whose open pull request passed CI on its newest commit and lacks a commit of master
  #     And no code review, or a review of that commit with any verdict
  #     And the branch needs a second CI run or not (conductor#777)
  #     When the walk runs
  #     Then the walk stops at MasterCurrent, whose fix updates the branch, or reaches the merge, only when NoShortcuts
  #     and CodeReviewPassed passed that commit. With no review of that commit it stops in Build at NoShortcuts or
  #     CodeReviewPassed
  property "ReviewBeforeBranchUpdate: a green branch behind master gets its update or merge only after its review" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            head <- member_of(["a1b2c3d", "0f9e8d7"]),
            verdict <- member_of([nil, "pass", "fail", "stop"]),
            second_ci <- boolean(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      behind =
        facts |> green_behind(head) |> second_ci(second_ci) |> reviewed(card, head, verdict)

      {walk, results} = Lifecycle.walk(card, behind, saved)
      ran = Lifecycle.ran(behind, results)

      if match?(%{check: MasterCurrent}, walk) or walk.stage == :review do
        assert match?(%{check: MasterCurrent}, walk) == second_ci, inspect(walk)
        assert {NoShortcuts, :pass} in ran, inspect(walk)
        assert {CodeReviewPassed, :pass} in ran, inspect(walk)
        assert verdict == "pass"
      end

      if verdict == nil and List.keymember?(ran, CIGreen, 0) and {CIGreen, :pass} in ran do
        assert %{stage: :build, check: check} = walk
        assert check in [NoShortcuts, CodeReviewPassed], inspect(walk)
      end
    end
  end

  # The walk runs CIGreen, then NoShortcuts and CodeReviewPassed, then CommentAnswered (conductor#696), then
  # Reversible, then MasterCurrent (conductor#630, conductor#652), and ReviewToDone holds neither Check of the review,
  # nor Reversible.
  test "BuildToReview runs the code review between CIGreen and MasterCurrent" do
    order = CheckTemplate.order(BuildToReview.checks())
    at = fn check -> Enum.find_index(order, &(&1 == check)) end

    assert at.(CIGreen) < at.(NoShortcuts)
    assert at.(NoShortcuts) < at.(CodeReviewPassed)
    assert at.(CodeReviewPassed) < at.(CommentAnswered)
    assert at.(CommentAnswered) + 1 == at.(Reversible)
    assert at.(Reversible) + 1 == at.(MasterCurrent)
    assert List.last(order) == MasterCurrent
    refute Reversible in ReviewToDone.checks()
    refute NoShortcuts in ReviewToDone.checks()
    refute CodeReviewPassed in ReviewToDone.checks()
  end

  #   Rule: No branch update for a Card that waits on the Owner (conductor#652)
  #     Given any Card state with the Irreversible label, an open pull request whose CI passed on its newest commit, a
  #     passed code review of that commit, and a branch behind master
  #     When the Owner has not granted its merge, and the walk runs
  #     Then the walk never stops at MasterCurrent, and no Command of its Event or of the merge queue updates its branch
  #     And with the Owner's grant of the merge, the walk goes on as the walk of the same Card with no label
  property "NoUpdateWhileOwnerWaits: no Command updates the branch of a Card that waits on the Owner" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            head <- member_of(["a1b2c3d", "0f9e8d7"]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      waiting =
        facts
        |> green_behind(head)
        |> reviewed(card, head, "pass")
        |> Facts.put(%Card{card: card, body: @valid_text, labels: ["change/irreversible"]})
        |> without_merge_grant()

      {walk, _results} = Lifecycle.walk(card, waiting, saved)
      refute match?(%{check: MasterCurrent}, walk), inspect(walk)

      # An account takes the label off: the walk stays the same (conductor#759, `OnceIrreversibleTheOwnerApproves`).
      history = Approval.marker(card, [], [%{by: "any", label: "change/irreversible"}])
      no_label = %Card{card: card, body: @valid_text, labels: []}
      label_off = waiting |> Facts.put(history) |> Facts.put(no_label)
      {walk_off, _results} = Lifecycle.walk(card, label_off, saved)
      assert walk_off == walk

      # Where the walk of the same Card that never had the label reaches MasterCurrent, the Irreversible Card waits at
      # Reversible.
      unlabeled = waiting |> never_irreversible() |> Facts.put(no_label)
      {walk_unlabeled, _results} = Lifecycle.walk(card, unlabeled, saved)

      if match?(%{check: MasterCurrent}, walk_unlabeled),
        do: assert(%{check: Reversible} = walk)

      if match?(%{check: Reversible}, walk) do
        assert %{stage: :build, fix: nil, fingerprint: nil} = walk
        event = %CardChanged{card: card, stage: :build, fix: nil, fingerprint: nil, head: head}

        updates =
          for command <- CommandPicker.pick(event) ++ CommandPicker.update(event),
              command.command == :update_branch,
              do: command

        assert updates == []

        # The merge queue holds no Card that waits on the Owner, in Build or in Review.
        for column <- ["Build", "Review"] do
          cards = %{card => %{walk: walk, facts: Map.put(waiting, :column, column)}}
          assert BuildQueue.merging(cards, [card], %{}) == []
        end

        # The Owner's grant of the merge: the walk goes on as the walk of the same Card with no label.
        granted = Map.update!(waiting, :approved, &Map.put(&1, :merge, true))
        {walk_granted, _results} = Lifecycle.walk(card, granted, saved)
        assert walk_granted == walk_unlabeled
      end
    end
  end

  #   Rule: No merge ahead of a Comment
  #     Given any Card state with an open pull request, and a Comment that its running Engineer has not answered
  #     When the walk runs
  #     Then it stops before Reversible, and picks no merge and no update of the branch
  property "NoMergeAheadOfAComment: no Card merges while its running Engineer has not answered a Comment" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            step <- StreamData.member_of([:untold, :told]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      fact = struct!(%Unanswered{card: card}, [{step, ["comment:1"]}])
      {walk, _results} = Lifecycle.walk(card, Facts.put(facts, fact), saved)

      if not match?(%{pull_request: %{merged: true}}, facts) do
        assert walk.stage in [:draft, :build]
        refute walk.check in [Reversible, MasterCurrent]
        refute walk.fix == :merge_pull_request
        cards = %{card => %{walk: walk, facts: Map.put(facts, :column, "Review")}}
        assert BuildQueue.merging(cards, [card], %{card => :ran}) == []
      end

      # With no running Engineer, the Comment changes no walk.
      {walk_plain, _results} = Lifecycle.walk(card, facts, saved)
      stopped = Facts.put(facts, Unanswered.engineer(fact, false))
      {walk_stopped, _results} = Lifecycle.walk(card, stopped, saved)
      assert walk_stopped == walk_plain
    end
  end

  # `facts` whose approval holds no grant of the merge; facts with no approval stay as they are.
  defp without_merge_grant(%{approved: %{} = approved} = facts),
    do: %{facts | approved: Map.delete(approved, :merge)}

  defp without_merge_grant(facts), do: facts

  # `facts` whose approval holds no Irreversible label; facts with no approval stay as they are.
  defp never_irreversible(%{approved: %{} = approved} = facts),
    do: %{facts | approved: %{approved | irreversible: false}}

  defp never_irreversible(facts), do: facts

  # `facts` with an open pull request whose CI passed on `head`, with every required check of `head` reported, and
  # that lacks a commit of master.
  defp green_behind(facts, head) do
    pull_request =
      facts[:pull_request] ||
        %Conductor.Core.Facts.PullRequest{card: CoreGenerators.card(), number: 1}

    facts
    |> Facts.put(
      struct!(pull_request,
        number: pull_request.number || 1,
        head: head,
        ci: "success",
        ci_commit: head,
        merged: false,
        behind: "9999999"
      )
    )
    |> Facts.put(%Conductor.Core.Facts.RequiredChecks{
      card: CoreGenerators.card(),
      commit: head,
      required: ["PR QA / test (pull_request)"],
      reported: ["PR QA / test (pull_request)"]
    })
  end

  # `facts` whose pull request needs a second CI run before its merge, or needs none (conductor#777).
  defp second_ci(facts, second_ci),
    do: Facts.put(facts, %{facts.pull_request | second_ci: second_ci})

  # `facts` with no code review when `verdict` is nil, and else with a review of `head` that gave `verdict`.
  defp reviewed(facts, _card, _head, nil), do: Map.delete(facts, :code_review)

  defp reviewed(facts, card, head, verdict),
    do:
      Facts.put(facts, %CodeReview{
        card: card,
        commit: head,
        round: 1,
        verdict: verdict,
        blocking: if(verdict == "pass", do: [], else: ["DOD 1"])
      })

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

  #   Rule: An approval ends at each move to Draft, also over a restart (conductor#740; docs/laws/core.md, Law 5.2.7)
  #     Given any order of the Owner's moves and grants, Conductor's own moves, its reads and its restarts
  #     When Conductor reads the Irreversible Card
  #     Then Reversible passes only with a grant that is newer than the last move to Draft, and a grant of a counting
  #     approval with no later move of the Owner still passes
  property "DraftEndsTheApproval: no Irreversible merge without a grant newer than the last move to Draft" do
    check all(
            steps <- StreamData.list_of(approval_step(), max_length: 25),
            max_runs: LawCases.max_runs(2_000)
          ) do
      world = %{
        column: "Draft",
        # The timeline of the Card on Gitea, oldest first, and the Facts of the StateKeeper, empty after a restart.
        history: [],
        facts: %{},
        # The model: a grant came after the last move to Draft; Conductor wrote an approval after the Owner's last
        # move; a grant came after such an approval.
        granted?: false,
        approved?: false,
        sure?: false
      }

      # Each case starts with a Card in Build whose approval Conductor wrote.
      steps = [{:owner, "Build"}, :read] ++ steps ++ [:read]
      Enum.reduce(steps, world, &approval_step/2)
    end
  end

  defp approval_step,
    do:
      StreamData.frequency([
        {3, StreamData.member_of([{:owner, "Draft"}, {:owner, "Build"}, {:owner, nil}])},
        {1, StreamData.constant({:owner, "Review"})},
        {2, StreamData.constant(:draft_and_back)},
        {2, StreamData.constant(:conductor)},
        {2, StreamData.constant(:grant)},
        {2, StreamData.constant(:restart)},
        {5, StreamData.constant(:read)}
      ])

  # The Owner drags the Card. A drag into the column that holds it is no move on Gitea.
  defp approval_step({:owner, column}, %{column: column} = world), do: world

  defp approval_step({:owner, column}, world) do
    granted? = world.granted? and column not in ["Draft", nil]

    write(
      %{world | column: column, granted?: granted?, approved?: false, sure?: false},
      "the-owner",
      nil
    )
  end

  # The Owner moves the Card to Draft and into Build again between two reads.
  defp approval_step(:draft_and_back, world),
    do: Enum.reduce([{:owner, "Draft"}, {:owner, "Build"}], world, &approval_step/2)

  # Conductor moves a Card forward only: into Build on the Owner's grant line, and into Review.
  defp approval_step(:conductor, %{column: "Draft"} = world),
    do: write(%{world | column: "Build"}, "conductor", nil)

  defp approval_step(:conductor, %{column: "Build"} = world),
    do: write(%{world | column: "Review"}, "conductor", nil)

  defp approval_step(:conductor, world), do: world

  defp approval_step(:grant, world) do
    sure? = world.sure? or (world.approved? and world.column in ["Build", "Review"])
    comments = for %{by: "conductor", comment: text} when text != nil <- world.history, do: text

    write(
      %{world | granted?: true, sure?: sure?},
      "conductor",
      Approval.merge_text("c#1", Approval.newest_key("c#1", comments) || "none", "merge c#1")
    )
  end

  defp approval_step(:restart, world), do: %{world | facts: %{}}

  # In Draft or off the Board, Conductor reads the column of a Card that it holds, and nothing of any other Card.
  defp approval_step(:read, %{column: column} = world) when column in ["Draft", nil] do
    if world.facts == %{},
      do: world,
      else: %{world | facts: Facts.put(world.facts, %Column{card: "c#1", column: column})}
  end

  defp approval_step(:read, world) do
    comments = for %{by: "conductor", comment: text} when text != nil <- world.history, do: text

    facts =
      world.facts
      |> Facts.put(%Card{card: "c#1", body: "The Card.", labels: ["change/irreversible"]})
      |> Facts.put(Approval.marker("c#1", comments, world.history))
      |> Facts.put(%Column{card: "c#1", column: world.column})

    passes? = Reversible.check(facts) == :pass
    if passes?, do: assert(world.granted?)
    if world.sure?, do: assert(passes?)

    # Conductor writes the approval that no comment holds yet.
    world = %{world | facts: facts}

    case Approval.changes(facts) do
      [%{input: :approved, text: text}] -> write(%{world | approved?: true}, "conductor", text)
      [] -> world
    end
  end

  defp write(world, by, comment),
    do: %{world | history: world.history ++ [%{by: by, comment: comment}]}

  #   Rule: Once Irreversible, the Owner approves the merge (conductor#759; docs/laws/core.md, Law 5.2.8)
  #     Given any order of label changes by any account, moves of the Owner, reads of Conductor and its restarts
  #     When Conductor reads the Card after its move into Build, with no grant of its merge
  #     Then Reversible waits if the Card had the Irreversible label once, and passes if it never had it
  property "OnceIrreversibleTheOwnerApproves: no change of a label makes a Card merge with less approval" do
    check all(
            steps <- StreamData.list_of(label_step(), max_length: 25),
            max_runs: LawCases.max_runs(2_000)
          ) do
      world = %{column: "Draft", labels: [], history: [], facts: %{}, had?: false}
      steps = steps ++ [{:move, "Build"}, :read, :restart, :read]
      Enum.reduce(steps, world, &label_step/2)
    end
  end

  defp label_step,
    do:
      StreamData.frequency([
        {3,
         StreamData.tuple({
           StreamData.member_of([:on, :off]),
           StreamData.member_of(["change/irreversible", "Building"]),
           StreamData.member_of(["conductor", "the-owner"])
         })},
        {2, StreamData.tuple({StreamData.constant(:move), CoreGenerators.column_name()})},
        {1, StreamData.constant(:restart)},
        {4, StreamData.constant(:read)}
      ])

  # An account puts a label on, or takes it off. Gitea writes an item only for a change.
  defp label_step({change, label, by}, world) do
    labels =
      if change == :on, do: Enum.uniq([label | world.labels]), else: world.labels -- [label]

    if labels == world.labels do
      world
    else
      had? = world.had? or label == "change/irreversible"
      %{world | labels: labels, had?: had?, history: world.history ++ [%{by: by, label: label}]}
    end
  end

  defp label_step({:move, column}, world), do: write(%{world | column: column}, "the-owner", nil)
  defp label_step(:restart, world), do: %{world | facts: %{}}

  defp label_step(:read, world) do
    comments = for %{by: "conductor", comment: text} when text != nil <- world.history, do: text

    facts =
      world.facts
      |> Facts.put(%Card{card: "c#1", body: "The Card.", labels: world.labels})
      |> Facts.put(Approval.marker("c#1", comments, world.history))
      |> Facts.put(%Column{card: "c#1", column: world.column})

    assert Reversible.check(facts) == if(world.had?, do: :wait, else: :pass)

    # Conductor writes a comment for each change that no comment holds yet.
    for %{text: text, key: key} <- Approval.changes(facts),
        key not in facts.approval_marker.reported,
        reduce: %{world | facts: facts},
        do: (world -> write(world, "conductor", text))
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
