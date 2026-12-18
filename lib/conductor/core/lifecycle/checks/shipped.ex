defmodule Conductor.Core.Lifecycle.Checks.Shipped do
  @moduledoc """
  Tells whether a merged Card works in production (conductor#514): it reads the statuses of the merge commit on master,
  where the smoke tests of the Card's Definition of Done report, as `CIEnded` and `CIGreen` read the statuses of the
  pull request's newest commit. It passes a Card whose text names no smoke test (no `:smoke` Fact) at once. It passes a
  green merge commit, fails a red one, and waits while the statuses are pending, or while none reported yet.

  It is the last Check of `ReviewToDone`, after `PullRequestMerged`. This is the Expand step of a new Check
  (docs/decisions/20261218020136-shipped-only-warns.md): its result never keeps a Card out of Done, so the walk of a
  merged Card gives `done` whatever it gives (`Conductor.Core.Lifecycle`). Conductor posts its result on the merge
  commit as `conductor/Shipped`, and a Fail also writes one warning on the Card that names each red status. No Command
  fixes it: the Owner runs it again with `run_check_again` once the smoke tests report.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The merge, its merge commit and the statuses on it; and whether the Card's text names a smoke test.
  @impl true
  def facts, do: [:pull_request, :smoke]

  @impl true
  def check(facts) when not is_map_key(facts, :smoke), do: :pass
  def check(%{pull_request: %{merged: true, merge_ci: "success"}}), do: :pass

  def check(%{pull_request: %{merged: true, merge_ci: ci}}) when ci in ~w(failure error),
    do: :fail

  def check(_facts), do: :wait

  @impl true
  def fix, do: nil

  # It waits on the smoke tests on master, which run after the merge.
  @impl true
  def outside_work?, do: true
end
