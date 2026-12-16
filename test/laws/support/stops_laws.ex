defmodule Conductor.Laws.Stops do
  @moduledoc """
  The laws of the Stops (conductor#491). Lynx states each law as a Lean theorem: for every input that `requires:`
  accepts, `expects:` returns `true`. Lean checks the proof of each theorem
  (`test/laws/support/lean/StopsLemmas.lean`). The laws job of CI verifies them with `Conductor.Laws.verify/0`.

  Lynx translates `Conductor.Core.Stops.Known.cause/2`, the last step of the Rules: it reads the Cause of the Rules
  against the finished Commands and the unknown Facts of the Card's view. `requires:` accepts every Cause of the Rules
  (or nil), by its kind, an atom (`cause_of/1`), every Stage, and every value of the view's fields that step reads. The rest of `Conductor.Core.Stops`
  (`changes/3`) reads times and texts, which Lynx does not translate: the property of `test/laws/stops_laws_test.exs`
  checks the same laws there, for every generated Card state.

  Each law is also a function: it returns `true` for an input where the law holds, and it raises where it does not.
  """

  # Its own top-level boundary: only the laws tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core],
    exports: []

  use Lynx.Laws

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

  # The fields of a Stop view that the last step of the Rules reads.
  defp view(stage, merged, ending, waiting, unreported),
    do: %{
      stage: stage,
      merged?: merged,
      ending?: ending,
      waiting?: waiting,
      unreported: unreported
    }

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
  defp cause_of(:session_not_ended), do: "session-not-ended"
  defp cause_of(:conductor_error), do: "conductor-error"
  defp cause_of(:engineer_waiting), do: "engineer-waiting"
  defp cause_of(:engineer_not_started), do: "engineer-not-started"
  defp cause_of(:no_reason), do: "no-reason"
  defp cause_of(_kind), do: nil

  defp stage?(stage), do: stage in [nil, :draft, :build, :review, :done]

  defp waiting?(waiting), do: is_boolean(waiting) or waiting == :unknown

  # The required checks with no status: none, unknown, or a map that names them.
  defp unreported?(unreported),
    do: is_nil(unreported) or unreported == :unknown or is_map(unreported)
end
