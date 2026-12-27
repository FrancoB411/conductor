defmodule Conductor.Core.Facts.MasterCI do
  @moduledoc """
  A Fact that the MasterCI Sensor reads every 30 seconds (conductor#777): the CI result of the newest commits of master of
  one repo. It is a Fact of no one Card. The StateKeeper keeps the newest one of each repo. The TechLead's to-do list
  shows a red master from it (`Conductor.Core.ToDo.red_master/2`), and Deploy takes the newest commit whose CI passed
  from it (`Conductor.Runtime.Deploy.Decision.newest_green/2`).

  `master_commits` holds the commits that a merge or a push put on master, the newest first, back to the newest one
  whose CI passed.
  """

  @typedoc """
  One commit of master: its CI result (`success`, `failure`, `pending`, or nil for none, such as a run that a newer commit
  cancelled), the names of its failed CI jobs, and the Card whose merge made it (nil for a commit of no Card).
  """
  @type commit :: %{
          sha: String.t(),
          ci: String.t() | nil,
          failed: [String.t()],
          card: String.t() | nil
        }

  @type t :: %__MODULE__{repo: String.t(), master_commits: [commit()]}

  @enforce_keys [:repo, :master_commits]
  defstruct [:repo, :master_commits]
end
