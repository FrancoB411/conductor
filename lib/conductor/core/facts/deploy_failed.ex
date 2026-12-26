defmodule Conductor.Core.Facts.DeployFailed do
  @moduledoc """
  A Fact that the check of Deploy reads on each of its passes (conductor#213): the last Deploy of Conductor that failed,
  from the failed-commit file `deploy-failed` (`Conductor.Runtime.Deploy.Copy`). `commit` is nil when no Deploy failed,
  or when a later Deploy passed and deleted the file. A commit that Deploy tries again
  gives no Fact (conductor#783). The StateKeeper keeps the newest one, and the TechLead's to-do list shows it as one item
  (`Conductor.Core.ToDo`).

  - `commit`: the master commit that failed its Deploy.
  - `step`: the step that failed: `checkout`, `build`, `migrate`, `start`, `smoke test`, or `the Deploy job` for a job
    that crashed.
  - `error`: why the step failed. It names the load of the workstation when the time of the Deploy ran out.
  - `log_tail`: the end of the build log of the copy that the Deploy built, as it was at the failure.
  """

  @type t :: %__MODULE__{
          commit: String.t() | nil,
          step: String.t() | nil,
          error: String.t() | nil,
          log_tail: String.t() | nil
        }

  defstruct [:commit, :step, :error, :log_tail]
end
