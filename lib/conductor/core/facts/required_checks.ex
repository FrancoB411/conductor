defmodule Conductor.Core.Facts.RequiredChecks do
  @moduledoc """
  A Fact the GitHost Sensor reads (conductor#122; guides/architecture/card-lifecycle.md, section 3): the checks that
  master requires of the Card's pull request, and the checks that reported a status on its newest commit (`commit`).
  The required checks are the jobs of the repo's CI files (`.gitea/workflows/`) on master that run on this pull
  request, by the path filters of each file and the files that the pull request changes (conductor#449), each named as the Git host names its status, such as `PR QA / test (pull_request)`. The StateKeeper keeps it as the
  Card's `:required_checks` Fact; the Check RequiredChecksReported reads it.

  `running` names the required checks whose status on `commit` is `pending`, and `ended_at` is the newest time, in Unix
  seconds, that the Git host stamped on a required check of `commit` that ended (nil for none). "No CI started after"
  reads them (`Conductor.Core.Stops.unreported/3`, conductor#673).
  """

  @type t :: %__MODULE__{
          card: String.t(),
          commit: String.t() | nil,
          required: [String.t()],
          reported: [String.t()],
          running: [String.t()],
          ended_at: integer() | nil
        }

  @enforce_keys [:card]
  defstruct [:card, :commit, :ended_at, required: [], reported: [], running: []]
end
