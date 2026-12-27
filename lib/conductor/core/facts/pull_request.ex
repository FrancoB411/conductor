defmodule Conductor.Core.Facts.PullRequest do
  @moduledoc """
  A Fact the GitHost Sensor reads: the pull request of a Card, its newest commit (`head`), its CI result, whether it
  is merged, and the paths of the files it changes (`files`) (guides/architecture/loop-and-state.md, section 3).
  `number` is nil while the Card has no pull request. `unlinked` is the number of an open pull request on the Card's
  branch that the Git host does not link to the Card, so a merge would not close it (conductor#160); nil for none.
  `behind` is the newest commit of master when the branch lacks it, and nil when the branch has the newest master
  (conductor#49): the Check MasterCurrent reads it.

  `second_ci` is false for a branch behind master that may merge with no second CI run (conductor#777,
  `with_second_ci/2`), and true in every other case.

  `title` is the title of the pull request (`NotDraft`), `mergeable` is false when the Git host reports a merge
  conflict with master (`NoConflicts`), and `ci_commit` is the commit whose statuses gave `ci` (`CommitMatches`)
  (conductor#122). Each is nil in a row saved before conductor#122, and in a Fact of the test GitHost that does not
  set it.

  `merge_commit` is the commit that the merge of the pull request made on master, nil before the merge (conductor#514).
  `merge_ci` is the combined state of the statuses on that commit (`success`, `failure` or `pending`; nil for none), and
  `merge_failed` names each red status, such as a smoke test. The GitHost Sensor reads them only for a merged Card whose
  text names a smoke test (`Conductor.Core.CardSpec.smoke?/1`): the Check `Shipped` passes any other Card at once.

  `pushed_at` is the time the Git host saw the newest push to the open pull request, in Unix seconds (conductor#533).
  "No CI started after" runs from it, so a restart of Conductor keeps the end of that wait. It is nil for a merged
  pull request, and in a Fact of a Git host that does not give it.

  `green_at` is the time CI turned green on `head`, in Unix seconds (conductor#537). The Git host stamped it on the
  newest status of the CI jobs of `head`, while `ci` is `success`. The merge budget of a Card in Review runs from it.
  So a late read or a restart of Conductor keeps it. It is nil while CI is not green, and in a Fact of a Git host that does not
  give it.

  `failed` names each commit of the pull request on which CI failed, oldest first, as the Git host read them from the
  commit statuses (conductor#544). The GitHost Sensor reads it only while CI on `head` failed, as it reads `merge_failed`
  only for a merged Card. It is nil while CI on `head` passes or runs, and in a Fact of a Git host that does not give it:
  `Conductor.Core.Facts.FailedCommits` then holds the list of the last red read.

  `failed_jobs` names each failed CI job of `head` and the Owner step that its log names (`owner_step`, the line that
  starts with `OWNER STEP:`, nil for none), from `Conductor.Core.CILog.owner_step/1` (conductor#674). `log` is
  `:missing` for a job whose log the Git host could not give at `read_at`: such a job names no Owner step, so it waits
  on the Engineer (conductor#737). The GitHost Sensor reads the log of each failed job of `head` once, and a missing log
  again after a minute. The list is nil while CI
  on `head` passes or runs, and empty in a Fact of a Git host that names no failed job. `owner_step` holds the Owner step of each
  failed job, one line each, when every failed job names one (`with_failed_jobs/2`): then CI waits on the Owner, not on
  the Engineer. It is nil otherwise.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          number: pos_integer() | nil,
          head: String.t() | nil,
          ci: String.t() | nil,
          merged: boolean(),
          files: [String.t()],
          unlinked: pos_integer() | nil,
          behind: String.t() | nil,
          second_ci: boolean(),
          title: String.t() | nil,
          mergeable: boolean() | nil,
          ci_commit: String.t() | nil,
          merge_commit: String.t() | nil,
          merge_ci: String.t() | nil,
          merge_failed: [String.t()],
          pushed_at: integer() | nil,
          green_at: integer() | nil,
          failed: [String.t()] | nil,
          failed_jobs: [failed_job()] | nil,
          owner_step: String.t() | nil
        }

  @typedoc """
  One failed CI job of `head`: the name of its check, the address of its run, the Owner step that its log names, or
  nil, and whether the Git host gave its log at the time `read_at`, in Unix seconds.
  """
  @type failed_job :: %{
          name: String.t(),
          address: String.t(),
          owner_step: String.t() | nil,
          log: :read | :missing,
          read_at: integer()
        }

  alias Conductor.Core.CILog
  alias Conductor.Core.SecondCI

  @enforce_keys [:card]
  defstruct [
    :card,
    :number,
    :head,
    :ci,
    :unlinked,
    :behind,
    :title,
    :mergeable,
    :ci_commit,
    :merge_commit,
    :merge_ci,
    :pushed_at,
    :green_at,
    :failed,
    :failed_jobs,
    :owner_step,
    merged: false,
    files: [],
    second_ci: true,
    merge_failed: []
  ]

  @doc """
  The failed CI job `job` with the Owner step that its log `log`, read at `at`, names (`Conductor.Core.CILog.owner_step/1`,
  conductor#674). nil `log` is a log that the Git host could not give (conductor#737).
  """
  @spec failed_job(%{name: String.t(), address: String.t()}, String.t() | nil, integer()) ::
          failed_job()
  def failed_job(%{name: name, address: address}, log, at),
    do: %{
      name: name,
      address: address,
      owner_step: log && CILog.owner_step(log),
      log: if(log, do: :read, else: :missing),
      read_at: at
    }

  @doc """
  `pull_request` with the answer to the question if it needs a second CI run before its merge (conductor#777), from
  `read`, what the GitHost read of the part of master that its branch lacks (`Conductor.Core.SecondCI.needed?/1`). nil
  `read` keeps the second CI run, and so does a branch that is not green yet.
  """
  @spec with_second_ci(t(), SecondCI.read() | nil) :: t()
  def with_second_ci(%__MODULE__{behind: behind, ci: "success"} = pull_request, %{} = read)
      when is_binary(behind),
      do: %{pull_request | second_ci: SecondCI.needed?(read)}

  def with_second_ci(pull_request, _read), do: %{pull_request | second_ci: true}

  @doc """
  `pull_request` with its failed jobs `jobs`, and the Owner steps that they name while CI on its newest commit failed
  (`Conductor.Core.CILog.owner_steps/1`, conductor#674). nil `jobs` gives no Owner step.
  """
  @spec with_failed_jobs(t(), [failed_job()] | nil) :: t()
  def with_failed_jobs(%__MODULE__{ci: ci} = pull_request, jobs) when ci in ~w(failure error),
    do: %{pull_request | failed_jobs: jobs, owner_step: CILog.owner_steps(jobs)}

  def with_failed_jobs(pull_request, _jobs),
    do: %{pull_request | failed_jobs: nil, owner_step: nil}
end
