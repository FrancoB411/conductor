defmodule Conductor.Core.Lifecycle.CheckTemplate do
  @moduledoc """
  The Check template: what each Check module gives (guides/architecture/modules.md, section 5). One pure `check/1` of
  a Card's Facts, the fix Command that the CommandPicker picks when the Check does not pass, the Facts that `check/1`
  reads, and whether the Check waits on outside work (`outside_work?/0`).

  A fix Command tries to make its Check pass, by the party that the design gives that fix to. `fix/0` gives nil only
  when a person must decide, such as the Owner's move into Build, or while Conductor waits on outside work, such as CI
  that runs (conductor#49; docs/decisions/20261205235729-commands-try-to-pass-their-checks.md).

  A Check waits on outside work when it passes only after a Command or the Owner does work outside Conductor, such as
  the code review or the merge. The walk runs the Checks that only read Facts before the Checks that wait on outside
  work, and keeps the order inside each group (`Conductor.Core.Lifecycle`), so the cheap Checks give their Fail first.

  The Fingerprinter hashes the Facts that `facts/0` names, and the StateKeeper reuses a saved result while that
  fingerprint stays the same (conductor#71). So `check/1` reads no Fact that `facts/0` does not name;
  test/architecture/fingerprint_lists_test.exs fails, and names the module, when it does.
  """

  @callback facts() :: [atom(), ...]

  @callback check(Conductor.Core.Lifecycle.facts()) :: :pass | :fail
  @callback fix() :: atom() | nil
  @callback outside_work?() :: boolean()

  @doc """
  `checks`, the Checks of one Transition, in the order the walk runs them: those that only read Facts first, then those
  that wait on outside work (`outside_work?/0`), each group in the order of `checks`.
  """
  @spec order([module()]) :: [module()]
  def order(checks) do
    {reads, outside} = Enum.split_with(checks, &(not &1.outside_work?()))
    reads ++ outside
  end
end
