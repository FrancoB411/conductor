defmodule Conductor.Laws.Stops do
  @moduledoc """
  The laws of the Stops (conductor#491, conductor#492, conductor#512, conductor#516, conductor#542, conductor#531,
  conductor#600). Lynx states each law as a Lean theorem: for every input that `requires:`
  accepts, `expects:` returns `true`. Lean checks the proof of each theorem
  (`test/laws/support/lean/StopsLemmas.lean`). The laws job of CI verifies them with `Conductor.Laws.verify/0`.

  Lynx translates `Conductor.Core.Stops.Known`, the last steps of the Rules: `cause/2` reads the Cause of the Rules
  against the finished Commands and the unknown Facts of the Card's view; `job/2` gives an idle Engineer's background
  job no person's Cause; `named/2` turns `no-reason` into Conductor's next Command (conductor#492); `stuck/2` keeps a
  refusal of the AI Coding Tool's guard only while the Engineer is stuck on it (conductor#512); `began/2` starts no Stop
  before Conductor's start, and `ender/2` names who ends each Stop (conductor#516). `requires:` accepts every Cause of the Rules
  (or nil), by its kind, an atom (`cause_of/1`), every Stage, and every value of the view's fields that step reads. The rest of `Conductor.Core.Stops`
  (`changes/3`) reads times and texts, which Lynx does not translate: the properties of `test/laws/stops_laws_test.exs`
  check the same laws there, for every generated Card state, and that no two Stops of a Card overlap.

  Each law is also a function: it returns `true` for an input where the law holds, and it raises where it does not.
  """

  # Its own top-level boundary: only the laws tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core],
    exports: []

  use Lynx.Laws

  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.CommitMatches
  alias Conductor.Core.Lifecycle.Checks.EpicTestMatchesFeature
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.Core.Lifecycle.Checks.NoConflicts
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.NotDraft
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.PullRequestOpen
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.Checks.Shipped
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Core.Stops.Known

  # No Stop contradicts a finished Command: a pull request that Conductor merged gives no Stop of a merge that waits,
  # and a session that no stop_engineer asked to end yet gives no session-not-ended.
  law(no_stop_contradicts_a_finished_command(kind, stage, merged, ending, waiting, unreported),
    requires: inputs?(kind, view(stage, merged, ending, waiting, unreported)),
    expects:
      agrees?(
        Known.cause(cause_of(kind), view(stage, merged, ending, waiting, unreported)),
        stage,
        merged,
        ending
      ),
    proof: ~LEAN"""
    exact NoStopContradictsAFinishedCommand.proof kind stage merged ending waiting unreported requires
    """
  )

  # An unread Fact never gives a Stop that says "nothing to wait on": with an unknown Build queue or unknown required
  # checks, the Cause is never no-reason.
  law(
    unknown_fact_never_says_nothing_to_wait_on(kind, stage, merged, ending, waiting, unreported),
    requires:
      inputs?(kind, view(stage, merged, ending, waiting, unreported)) and
        (waiting == :unknown or unreported == :unknown),
    expects:
      Known.cause(cause_of(kind), view(stage, merged, ending, waiting, unreported)) != "no-reason",
    proof: ~LEAN"""
    exact UnknownFactNeverSaysNothingToWaitOn.proof kind stage merged ending waiting unreported requires
    """
  )

  # An unread Card keeps its open Stop (conductor#542): the law above, for a Card with no Facts. Whatever the Cause of
  # the Rules and the rest of the view, a Card that the StateKeeper holds no Facts of (`over: :not_open`), such as after
  # a start, gives `:unknown`, so `Conductor.Core.Stops.changes/3` keeps the open Stop with its id and starts none.
  law(an_unread_card_keeps_its_open_stop(kind, stage, merged, ending, waiting, unreported),
    requires: inputs?(kind, view(stage, merged, ending, waiting, unreported)),
    expects:
      Known.cause(cause_of(kind), unread(stage, merged, ending, waiting, unreported)) == :unknown,
    proof: ~LEAN"""
    exact AnUnreadCardKeepsItsOpenStop.proof kind stage merged ending waiting unreported requires
    """
  )

  # An unread Card starts no Stop from its Facts (conductor#600): while the StateKeeper did not read the Card since its
  # newest write (`unread?`), each Cause that the Card's Facts give is `:unknown`, so
  # `Conductor.Core.Stops.changes/3` keeps the open Stop and starts none. Only a finished Command says more: a pull
  # request that Conductor merged gives no Stop of a merge that waits in Review (nil).
  law(
    an_unread_card_starts_no_stop_from_its_facts(
      kind,
      stage,
      merged,
      ending,
      waiting,
      unreported
    ),
    requires: inputs?(kind, view(stage, merged, ending, waiting, unreported)) and of_facts?(kind),
    expects:
      waits_on_a_read?(
        Known.cause(cause_of(kind), written(stage, merged, ending, waiting, unreported)),
        stage,
        merged
      ),
    proof: ~LEAN"""
    exact AnUnreadCardStartsNoStopFromItsFacts.proof kind stage merged ending waiting unreported requires
    """
  )

  # No Card state falls to no-reason (conductor#492), and each stopped state is true now and names someone who can end
  # it (conductor#516). A Card that no Rule names waits on Conductor's next Command, so whatever the Cause of the Rules
  # and whether its wait passed (`over`), the Cause is never no-reason. Its Stop names who ends it: CI only while its
  # wait runs, else the Build queue or the TechLead. A Stop that the Rules start at `start` starts no earlier than
  # Conductor's start `known` (Unix seconds, nil for unknown). A Stop's Cause matches the Check that stops the walk
  # (conductor#531): for each Check `check` and each result, `Known.waits_on/2` gives a Cause of CI only for a Check of
  # CI.
  law(no_state_falls_to_no_reason(kind, over, start, known, check, result),
    requires:
      kind?(kind) and is_boolean(over) and is_integer(start) and integer_or_nil?(known) and
        check?(check) and result?(result),
    expects:
      Known.named(cause_of(kind), over) != "no-reason" and
        ends?(Known.named(cause_of(kind), over), over) and
        not_before?(Known.began(start, known), known) and
        ci_check?(check, Known.waits_on(check, result)),
    proof: ~LEAN"""
    exact NoStateFallsToNoReason.proof kind over start known check result requires
    """
  )

  # An Engineer's own background job is no person's decision (conductor#492): while a job runs, the Cause of an idle
  # Engineer's Card is never owner-decision or no-reason, and with no job each Cause stays.
  law(a_background_job_is_no_persons_decision(kind, jobs),
    requires: kind?(kind) and is_boolean(jobs),
    expects: waits_right?(Known.job(cause_of(kind), jobs), cause_of(kind), jobs),
    proof: ~LEAN"""
    exact ABackgroundJobIsNoPersonsDecision.proof kind jobs requires
    """
  )

  # No Card is stopped by a refusal that the Engineer moved past (conductor#512): after each hook that is no new
  # refusal, no end of the turn right after the refusal, and no idle notice after that end, the Engineer is stuck on no
  # refusal.
  # `Conductor.Core.Stops` gives `guard-refused` only to an Engineer that is stuck.
  law(no_card_is_stopped_by_a_refusal_the_engineer_moved_past(stuck, kind),
    requires: stuck?(stuck) and hook_kind?(kind) and moves_past?(stuck, kind),
    expects: Known.stuck(stuck, kind) == nil,
    proof: ~LEAN"""
    exact NoCardIsStoppedByARefusalTheEngineerMovedPast.proof stuck kind requires
    """
  )

  # True when the Stop of `cause` names who can end it, when `over` tells whether its wait passed: none for no Stop, CI
  # only while its wait runs, Conductor only before its one restart of a logged-out Engineer (conductor#564), else the
  # Build queue or the TechLead (conductor#516).
  defp ends?(cause, over), do: ends_right?(cause, Known.ender(cause, over), over)

  defp ends_right?(nil, ender, _over), do: ender == nil
  defp ends_right?(_cause, "ci", over), do: not over
  defp ends_right?(_cause, "conductor", over), do: not over
  defp ends_right?(_cause, ender, _over), do: ender == "build-queue" or ender == "tech-lead"

  # True when `began` is no earlier than Conductor's start `from`, or `from` is unknown (conductor#516).
  defp not_before?(_began, nil), do: true
  defp not_before?(began, from), do: began >= from

  defp integer_or_nil?(from), do: is_nil(from) or is_integer(from)

  # True when `cause` names CI only for a Check of CI (conductor#531): `ci-running` for RequiredChecksReported or
  # CIEnded, `ci-failed` for CIGreen.
  defp ci_check?(check, "ci-running"), do: check == RequiredChecksReported or check == CIEnded
  defp ci_check?(check, "ci-failed"), do: check == CIGreen
  defp ci_check?(_check, _cause), do: true

  # Each Check of the walk (`Conductor.Core.Lifecycle.checks/0`), or nil for a walk that no Check stops.
  defp check?(check),
    do:
      check in [
        nil,
        MovedIntoBuild,
        NoBlockers,
        SpecValid,
        PullRequestOpen,
        NotDraft,
        CommitMatches,
        NoConflicts,
        ReviewNotFailed,
        EpicTestMatchesFeature,
        RequiredChecksReported,
        CIEnded,
        CIGreen,
        MasterCurrent,
        NoShortcuts,
        CodeReviewPassed,
        Reversible,
        PullRequestMerged,
        Shipped
      ]

  # Each result of a Check, or nil for a walk that no Check stops.
  defp result?(result), do: result in [nil, :pass, :fail, :wait]

  # True when `result` waits on no person while a job runs, and is `cause` itself with no job.
  defp waits_right?(result, _cause, true),
    do: result != "owner-decision" and result != "no-reason"

  defp waits_right?(result, cause, false), do: result == cause

  # The fields of a Stop view that the last step of the Rules reads.
  defp view(stage, merged, ending, waiting, unreported),
    do: %{
      stage: stage,
      merged?: merged,
      ending?: ending,
      waiting?: waiting,
      unreported: unreported
    }

  # The view of a Card that the StateKeeper holds no Facts of (conductor#542).
  defp unread(stage, merged, ending, waiting, unreported),
    do: %{
      stage: stage,
      merged?: merged,
      ending?: ending,
      waiting?: waiting,
      unreported: unreported,
      over: :not_open
    }

  # The view of a Card that the StateKeeper did not read since its newest write (conductor#600).
  defp written(stage, merged, ending, waiting, unreported),
    do: %{
      stage: stage,
      merged?: merged,
      ending?: ending,
      waiting?: waiting,
      unreported: unreported,
      unread?: true
    }

  # Each Cause that the Card's Facts give, by its kind (conductor#600): a read of the Card can change it.
  defp of_facts?(:ci_running), do: true
  defp of_facts?(:ci_failed), do: true
  defp of_facts?(:merge_not_run), do: true
  defp of_facts?(:owner_decision), do: true
  defp of_facts?(:pull_request_unlinked), do: true
  defp of_facts?(:no_reason), do: true
  defp of_facts?(_kind), do: false

  # True when `result` starts no Stop and keeps the open one (`:unknown`), or is no Stop at all after Conductor merged
  # the pull request of a Card in Review.
  defp waits_on_a_read?(:unknown, _stage, _merged), do: true
  defp waits_on_a_read?(nil, :review, true), do: true
  defp waits_on_a_read?(_result, _stage, _merged), do: false

  defp inputs?(kind, %{
         stage: stage,
         merged?: merged,
         ending?: ending,
         waiting?: waiting,
         unreported: unreported
       }),
       do:
         kind?(kind) and stage?(stage) and is_boolean(merged) and is_boolean(ending) and
           waiting?(waiting) and unreported?(unreported)

  # True when `result` says nothing that a finished Command contradicts.
  defp agrees?(result, stage, merged, ending),
    do:
      not (merged and stage == :review and waits_on_merge?(result)) and
        (ending or result != "session-not-ended")

  defp waits_on_merge?("merge-not-run"), do: true
  defp waits_on_merge?("owner-decision"), do: true
  defp waits_on_merge?("no-reason"), do: true
  defp waits_on_merge?(_result), do: false

  # Each Cause that the Rules of `Conductor.Core.Stops` give, by an atom of its own, or nil for none: Lean splits a law
  # over atoms at once, and `cause_of/1` gives the Cause itself.
  defp kind?(kind), do: kind == nil or cause_of(kind) != nil

  defp cause_of(nil), do: nil
  defp cause_of(:owner_decision), do: "owner-decision"
  defp cause_of(:guard_refused), do: "guard-refused"
  defp cause_of(:blocked), do: "blocked"
  defp cause_of(:spec_invalid), do: "spec-invalid"
  defp cause_of(:pull_request_unlinked), do: "pull-request-unlinked"
  defp cause_of(:ci_running), do: "ci-running"
  defp cause_of(:ci_failed), do: "ci-failed"
  defp cause_of(:merge_not_run), do: "merge-not-run"
  defp cause_of(:merge_waiting), do: "merge-waiting"
  defp cause_of(:session_not_ended), do: "session-not-ended"
  defp cause_of(:conductor_error), do: "conductor-error"
  defp cause_of(:engineer_waiting), do: "engineer-waiting"
  defp cause_of(:engineer_not_started), do: "engineer-not-started"
  defp cause_of(:logged_out), do: "logged-out"
  defp cause_of(:no_reason), do: "no-reason"
  defp cause_of(_kind), do: nil

  defp stage?(stage), do: stage in [nil, :draft, :build, :review, :done]

  # How the Engineer is stuck on a refusal, and the kind of its next hook (`Conductor.Core.Stops.Known`).
  defp stuck?(stuck), do: stuck in [nil, :newest, :turn_ended]
  defp hook_kind?(kind), do: kind in [:refusal, :turn_end, :idle_notice, :other]

  # True when a hook of `kind` moves the Engineer past the refusal that it was stuck on as `stuck`: each hook does, but
  # a new refusal, the end of the turn right after the refusal, and an idle notice after that end.
  defp moves_past?(_stuck, :refusal), do: false
  defp moves_past?(:newest, :turn_end), do: false
  defp moves_past?(:turn_ended, :idle_notice), do: false
  defp moves_past?(_stuck, _kind), do: true

  defp waiting?(waiting), do: is_boolean(waiting) or waiting == :unknown

  # The required checks with no status: none, unknown, or a map that names them.
  defp unreported?(unreported),
    do: is_nil(unreported) or unreported == :unknown or is_map(unreported)
end
