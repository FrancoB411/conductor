defmodule Conductor.Runtime.Deploy do
  @moduledoc """
  Deploy: Conductor deploys each new master commit of itself with no restart by hand (conductor#40,
  guides/architecture/ui-and-operations.md, section 4). Two copies of Conductor, Blue and Green, run in two worktrees.
  One `flock` lock decides which copy does the work. A new commit goes to the free copy, which smoke tests itself
  before it may take the lock, and the old copy hands the lock over and exits.

  - `Deploy.Supervisor`: the lock and the work of a copy, which the app starts.
  - `Deploy.Lock`: the lock; the work starts only in the copy that holds it.
  - `Deploy.Migrations`: the migrations that a copy runs after it takes the lock, before its work.
  - `Deploy.Check`: the check of master on the Poller, and the Deploy job.
  - `Deploy.Standby`: the job: the build, the start and the smoke wait of the free copy.
  - `Deploy.Tester`: the smoke test that a standby runs on itself.
  - `Deploy.Decision`: the pure decisions.
  - `Deploy.Copy`: the names, folders, ports and files of the two copies.

  Deploy is a boundary of its own inside Runtime: it calls the Shell Adapter for each OS call, and the GitHost Adapter
  for the Board read of its smoke test. Runtime itself calls no Adapter.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Runtime, Conductor.Adapters, Conductor.Tokens],
    exports: [Supervisor]
end
