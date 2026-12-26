defmodule Conductor.Core.Facts.CiJobs do
  @moduledoc """
  A Fact that the CI Sensor reads every 10 minutes (conductor#670): the runs of CI that are new, that went on, or that
  the StateKeeper does not hold yet, each with its jobs. It is a Fact of no one Card. The StateKeeper keeps the runs of
  the last 7 days, and `Conductor.Core.CiCatalog` calculates the times and the budgets from them.
  """

  alias Conductor.Core.CiCatalog

  @type t :: %__MODULE__{ci_runs: [CiCatalog.run()]}

  @enforce_keys [:ci_runs]
  defstruct [:ci_runs]
end
