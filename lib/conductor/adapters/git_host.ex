defmodule Conductor.Adapters.GitHost do
  @moduledoc """
  Connects to the Git host (guides/architecture/modules.md, section 7). The GitHost Sensor and the Board Sensor read a
  Card through it, and the GitHost Sensor reads every comment on a Card and its pull request (conductor#57). The MergePullRequest Command merges, the StartEngineer Command adds the `Building` label and the
  StopEngineer Command removes it, the PostChecks Command posts the result of each Check on the Card's pull request as one commit status
  (conductor#54), the MoveCard Command moves a Card and the ReportChange Command writes a comment through it. The
  ReviewCode Command reads the Card's comments and the diff of its pull request, and writes its review comment, through
  it; the GitHost Sensor reads the newest review from the comments (conductor#165). The GitHost Sensor reads the
  dependencies of the open Cards of the roadmap milestone and of the open Cards on the Board, with the count of each
  milestone that holds one (conductor#302, conductor#465), every Card of each such milestone of a Board Card, open and
  closed, in every repo of the org (`milestone_cards/1`, conductor#476, conductor#483), and the roadmap graph file through it, and the RedrawRoadmap Command writes the new
  graph file on its own branch through it (conductor#73, conductor#161). The FindShortcuts Command reads the files of
  one commit through it (conductor#198). The LinkBlocker and UnlinkBlocker Commands write and remove a dependency of a
  Card through it (`link_blocker/2`, `unlink_blocker/2`, conductor#338). The GitHost Sensor reads the column of each open blocker of a Card, and the
  checks that the repo's CI files require, through it (conductor#122). The Query `ci_log` reads the log of each failed CI
  job of a red commit through it (`failed_job_logs/2`, conductor#341). The CI Sensor reads the runs, the jobs and the
  workflows of CI through it (`ci_runs/1`, conductor#670). The MasterCI Sensor reads the newest commits of master through
  it (`master_commits/1`), and the GitHost Sensor and the MergePullRequest Command read what master gained since a branch
  last held it (`newer_master/4`, conductor#777). `add/2` adds one Card that
  is in no column to a column of the Board (conductor#77). Conductor never adds Cards to the Board on its own: only a
  Command that needs its own Card on the Board will add that one Card, to Draft (conductor#49). The MergePullRequest
  and UpdateBranch Commands update a pull request's branch from master through it (`update_branch/1`, conductor#49).

  Each Git host is one module that implements this behaviour. The config names the one in use
  (`config :conductor, :git_host`): `Conductor.Adapters.GitHost.Gitea` (`git_host/gitea.ex`), which reads and merges
  only the Cards of one Gitea project. The tests of card 4 name the in-memory test GitHost
  (`test/support/adapters/git_host/fake.ex`).
  """

  alias Conductor.Adapters.GitHost.MarkerSignature

  @typedoc "A Card, named as `<repo>#<number>`."
  @type card :: String.t()

  @typedoc """
  The pull request of a Card: its number, its newest commit, its CI result and whether it is merged. A pull request that
  the Git host does not link to the Card has no number, and `unlinked` names it (conductor#160). `behind` is the newest
  commit of master when the branch lacks it, and nil when the branch has the newest master (conductor#49).

  `title`, `mergeable` (false on a merge conflict with master), `ci_commit` (the commit whose statuses gave `ci`),
  `base` (the newest commit of master) and `reported` (the names of the CI checks that reported a status on `head`)
  serve the Checks of conductor#122. `pushed_at` is the time the Git host saw the newest push to an open pull request,
  in Unix seconds. "No CI started after" runs from it (conductor#533). `running` names the CI checks whose status on
  `head` is pending, and `ended` gives the time each other CI check of `head` ended, by its name, in Unix seconds
  (conductor#673). `green_at` is the time CI turned green on
  `head`, in Unix seconds, nil while it is not green (conductor#537). `failed` names each commit of the pull request on
  which CI failed, oldest first, while CI on `head` failed, and is nil otherwise (conductor#544). `red_jobs` holds each
  CI job that failed on `head`, but a cancelled one (conductor#737). `timeline` holds each comment on the Card, each
  move of it between the columns and each change of its labels, oldest first, also for a Card with no pull request
  (conductor#740, conductor#759). A Git host may leave them out.
  """
  @type pull_request :: %{
          required(:number) => pos_integer() | nil,
          required(:head) => String.t() | nil,
          required(:ci) => String.t() | nil,
          required(:merged) => boolean(),
          required(:unlinked) => pos_integer() | nil,
          optional(:behind) => String.t() | nil,
          optional(:title) => String.t() | nil,
          optional(:mergeable) => boolean() | nil,
          optional(:ci_commit) => String.t() | nil,
          optional(:base) => String.t() | nil,
          optional(:reported) => [String.t()],
          optional(:red_jobs) => [red_job()],
          optional(:running) => [String.t()],
          optional(:ended) => %{String.t() => integer()},
          optional(:merge_commit) => String.t() | nil,
          optional(:pushed_at) => integer() | nil,
          optional(:green_at) => integer() | nil,
          optional(:failed) => [String.t()] | nil,
          optional(:timeline) => timeline()
        }

  @typedoc """
  The comments on a Card, its moves between the columns and the changes of its labels, oldest first (conductor#740,
  conductor#759): the account that did each one, and the text of the comment, nil for a move, or the name of the label
  that came or went. The Git host names no column of a move.
  """
  @type timeline :: [
          %{
            required(:by) => String.t(),
            optional(:comment) => String.t() | nil,
            optional(:label) => String.t()
          }
        ]

  @typedoc """
  The statuses of a merge commit on master (conductor#514): their combined state (`success`, `failure` or `pending`;
  nil for none; a cancelled CI job with no red status beside it gives `pending`, conductor#777), and the name of each red
  status, such as a smoke test. `jobs` holds the result of each CI job that ended on the commit, by the name of its status (conductor#671): a job that runs, or that a newer run cancelled, has
  none. A Git host may leave it out.
  """
  @type merge_statuses :: %{
          required(:ci) => String.t() | nil,
          required(:failed) => [String.t()],
          optional(:jobs) => %{String.t() => :passed | :failed}
        }

  @typedoc """
  One failed CI job of a commit (conductor#737): the name of its check, and the address of its run. A new run of the
  same check has a new address.
  """
  @type red_job :: %{name: String.t(), address: String.t()}

  @typedoc "The log of one failed CI job: the name of its check and the text of its log (conductor#341)."
  @type job_log :: %{name: String.t(), log: String.t()}

  @typedoc """
  The text of a Card (the body of its issue), the names of its labels, the ids of its labels by name, the time of the newest edit of its issue,
  the state of its issue: `"open"` or `"closed"`, and the id of the milestone that holds it, nil for none (conductor#425).
  """
  @type card_text :: %{
          body: String.t(),
          labels: [String.t()],
          label_ids: %{String.t() => [integer()]},
          updated_at: String.t() | nil,
          state: String.t(),
          milestone: pos_integer() | nil
        }

  @typedoc """
  The result of one Check that the GitHost posts (conductor#54): Pass, Fail, Wait while outside work still runs
  (conductor#470), or `{:wait, words}` with the words that say what it waits for (conductor#696), a Score with its maximum and its Threshold, or `:out_of_budget` for a Check whose outside work ran
  out of its budget.
  """
  @type check_result ::
          :pass
          | :fail
          | :wait
          | {:wait, String.t()}
          | :out_of_budget
          | %{score: non_neg_integer(), max: pos_integer(), threshold: non_neg_integer()}

  @doc """
  Posts the result of the Check named `check`, such as `CIGreen`, on the commit `head` of the Card's repo, as the commit
  status `conductor/<check>` (conductor#54). A new post of the same Check on the same commit replaces the old one.
  """
  @callback post_status(card(), head :: String.t(), check :: String.t(), check_result()) ::
              :ok | {:error, term()}

  @doc """
  The text and the label names of the Card, the time of the newest edit of its issue, the issue's state, and the id of
  its milestone.
  """
  @callback card(card()) :: {:ok, card_text()} | {:error, term()}

  @doc "The address of the Card's page, the form that the Owner opens from any device (conductor#505)."
  @callback card_link(card()) :: String.t()

  @doc "The paths of the files that the pull request numbered `number` of the Card's repo changes."
  @callback changed_files(card(), number :: pos_integer()) ::
              {:ok, [String.t()]} | {:error, term()}

  @doc "Writes a comment with the text `body` on the Card."
  @callback add_comment(card(), body :: String.t()) :: :ok | {:error, term()}

  @doc """
  The text of each comment on the Card that Conductor's own account wrote, oldest first (conductor#165). All sessions
  share that account, so read each marker that becomes a Fact with `markers/1`, never with this function (conductor#760).
  """
  @callback comments(card()) :: {:ok, [String.t()]} | {:error, term()}

  @typedoc """
  One comment on a Card or on its pull request (conductor#57): its id on the Git host, its text, where it is, and the
  time of its last write in ISO 8601 (conductor#760), which a Git host may leave out.
  """
  @type comment :: %{
          required(:id) => pos_integer(),
          required(:body) => String.t(),
          required(:on) => :card | :pull_request,
          optional(:written_at) => String.t()
        }

  @doc """
  Each comment on the Card, then each comment on its pull request numbered `number` (none for nil), oldest first, of
  any account (conductor#57). The GitHost Sensor keeps those of a person as the Card's `Comments` Fact.
  """
  @callback discussion(card(), number :: pos_integer() | nil) ::
              {:ok, [comment()]} | {:error, term()}

  @doc "The diff of the pull request numbered `number` of the Card's repo (conductor#165)."
  @callback diff(card(), number :: pos_integer()) :: {:ok, String.t()} | {:error, term()}

  @doc ~s(The Board column of the Card, such as `"Draft"` or `"Build"`.)
  @callback column(card()) :: {:ok, String.t()} | {:error, term()}

  @doc """
  The open or merged pull request that the Git host links to the Card, by the Git host's own rule; or the open pull
  request on the Card's branch that it does not link (`unlinked`); or nil when the Card has neither (conductor#160).
  """
  @callback pull_request(card()) :: {:ok, pull_request() | nil} | {:error, term()}

  @doc """
  The log of each CI job that failed on the commit `commit` of the Card's repo, by the name of its check (conductor#341):
  the red CI jobs that make the CI result of `pull_request/1` red. The tool `ci_log` answers the failed lines of each
  log.
  """
  @callback failed_job_logs(card(), commit :: String.t()) ::
              {:ok, [job_log()]} | {:error, term()}

  @doc """
  The log of the failed CI job `job`, one of the `red_jobs` of `pull_request/1` (conductor#737). So an error of one log
  hides no other log. A Git host that gives no `red_jobs` leaves it out.
  """
  @callback job_log(card(), red_job()) :: {:ok, String.t()} | {:error, term()}
  @optional_callbacks job_log: 2

  @typedoc """
  One run of CI (conductor#670): its repo with its default branch, its id, the file name of its workflow, the time of its
  start in Unix seconds, and whether it is over.
  """
  @type ci_run :: %{
          required(:repo) => String.t(),
          required(:branch) => String.t(),
          required(:id) => integer(),
          required(:file) => String.t(),
          required(:created_at) => integer(),
          required(:over?) => boolean(),
          optional(atom()) => term()
        }

  @typedoc """
  One job of a run of CI (conductor#670). It is `:queued` while it waits for a runner, and `:blocked` while it waits for
  another job. Each time is in Unix seconds, nil for none. `again?` is true for a job that ran again.
  """
  @type ci_job :: %{
          name: String.t(),
          status: :queued | :blocked | :running | :done,
          conclusion: String.t() | nil,
          started_at: integer() | nil,
          ended_at: integer() | nil,
          again?: boolean()
        }

  @typedoc "The CI file of a workflow: its repo, the branch to read, and its name in the folder (conductor#670)."
  @type ci_file :: %{repo: String.t(), branch: String.t(), file: String.t()}

  @typedoc "The name of a workflow, and the names of the jobs that each of its jobs needs, by its name (conductor#670)."
  @type ci_workflow :: %{name: String.t(), needs: %{String.t() => [String.t()]}}

  @doc """
  Runs of CI of each repo of the org (conductor#670): the newest page, and the page after the first `held` runs of the
  repo, so a caller that holds the newest runs gets the older ones too.
  """
  @callback ci_runs(held :: %{String.t() => pos_integer()}) ::
              {:ok, [ci_run()]} | {:error, term()}

  @doc "The jobs of the run `run` (conductor#670); none for a run that the Git host deleted."
  @callback ci_jobs(ci_run()) :: {:ok, [ci_job()]} | {:error, term()}

  @doc """
  The workflow of the file `file` on `branch` of `repo` (conductor#670). A file that is not there gives its own name, and
  no jobs.
  """
  @callback ci_workflow(ci_file()) :: {:ok, ci_workflow()} | {:error, term()}
  @optional_callbacks ci_runs: 1, ci_jobs: 1, ci_workflow: 1

  @typedoc """
  What a branch behind master and master changed since the branch last held it (conductor#777), as
  `Conductor.Core.SecondCI.needed?/1` reads it: the files that the pull request changes, with the old path of each renamed
  one; the files of each commit of master that the branch lacks (`:unknown` when the Git host does not name them all);
  and the CI result of the newest commit of master, as `t:master_commit/0` gives it.
  """
  @type newer_master :: %{
          changed: [String.t()],
          gained: [String.t()] | :unknown,
          master_ci: String.t() | nil
        }

  @doc """
  What the open pull request `number` of the Card at the commit `head`, and master at `master`, changed since the branch
  last held master (conductor#777).
  """
  @callback newer_master(
              card(),
              number :: pos_integer(),
              head :: String.t(),
              master :: String.t()
            ) :: {:ok, newer_master()} | {:error, term()}

  @typedoc """
  One commit of master (conductor#777): its CI result, `success`, `failure` or `pending`, or nil for none; the names of its
  failed CI jobs; and the Card whose merge made it, nil for a commit of no Card. The CI of master holds only the jobs of
  the workflows that run on a pull request and at each push to master. A run that a newer commit cancelled gives none.
  """
  @type master_commit :: %{
          sha: String.t(),
          ci: String.t() | nil,
          failed: [String.t()],
          card: card() | nil
        }

  @doc """
  The commits that a merge or a push put on master of `repo` (conductor#777), the newest first, back to the newest one
  whose CI passed, and at most the newest 20.
  """
  @callback master_commits(repo :: String.t()) :: {:ok, [master_commit()]} | {:error, term()}
  @optional_callbacks newer_master: 4, master_commits: 1

  @doc """
  The statuses on the merge commit `commit` of the Card's repo, but Conductor's own `conductor/` statuses
  (conductor#514): those of the CI jobs of master and those that a script posts, such as the smoke test of
  `dendral infra apply`. The Check `Shipped` reads them.
  """
  @callback merge_statuses(card(), commit :: String.t()) ::
              {:ok, merge_statuses()} | {:error, term()}

  @doc """
  Merges the Card's pull request when its newest commit is still `head`. A branch with a newer commit gives
  `{:error, {:head_moved, head, newest}}`, and nothing merges (conductor#728). A refused merge of a branch that lacks the
  newest master gives `{:error, {:behind_master, head, why}}` (conductor#49); a Card in no column of the Board gives
  `{:error, {:not_in_project, project}}`. A pull request that is merged already gives `:ok`, at any head: the merge is
  done (conductor#307). A Card with no open or merged pull request gives `{:error, {:no_pull_request, card}}`.
  """
  @callback merge(card(), head :: String.t()) :: :ok | {:error, term()}

  @doc """
  Updates the branch of the Card's open pull request from master, with a merge commit (conductor#49). A branch that the
  Git host cannot update, as master changed the same lines, gives `{:error, {:conflict, reason}}`, with the Git host's
  reason. A merged pull request gives `:ok`: its branch needs no update (conductor#307). A Card with no open or merged
  pull request gives `{:error, {:no_pull_request, card}}`.
  """
  @callback update_branch(card()) :: :ok | {:error, {:conflict, String.t()} | term()}

  @doc ~s(The Cards in one column of the Board, such as `"Build"`, in the Owner's Board order, the top Card first.)
  @callback cards_in(column :: String.t()) :: {:ok, [card()]} | {:error, term()}

  @doc "Adds the label named `label` to the Card."
  @callback add_label(card(), label :: String.t()) :: :ok | {:error, term()}

  @doc "Removes the label named `label` from the Card; `:ok` when the Card has no such label (conductor#83)."
  @callback remove_label(card(), label :: String.t()) :: :ok | {:error, term()}

  @doc "Moves the Card into the Board column named `column`."
  @callback move(card(), column :: String.t()) :: :ok | {:error, term()}

  @doc "Adds the Card, which is in no column of the Board, to the Board column named `column`."
  @callback add(card(), column :: String.t()) :: :ok | {:error, term()}

  @typedoc "An open Card of a repo, and its title."
  @type titled :: %{card: card(), title: String.t()}

  @typedoc """
  A Card that another Card waits on: its title, whether it is still open, and the title of its milestone, nil for none
  (conductor#476). A Git host may leave the milestone out.
  """
  @type blocker :: %{
          required(:card) => card(),
          required(:title) => String.t(),
          required(:open) => boolean(),
          optional(:milestone) => String.t() | nil
        }

  @typedoc "A Card of a milestone, open or closed: its title, and whether it is still open (conductor#476)."
  @type member :: %{card: card(), title: String.t(), open: boolean()}

  @typedoc ~s(A file on a branch: its text, and the commit that last changed it; `""` and nil when it has no such file.)
  @type file :: %{text: String.t(), commit: String.t() | nil}

  @doc """
  The files of `ref`, a commit or a branch, of the repo `repo` (conductor#198): each `{path, text}`, with the path from
  the root of the repo. The FindShortcuts Command searches them for the shortcut tags that a Card fixes.
  """
  @callback archive(repo :: String.t(), ref :: String.t()) ::
              {:ok, [{String.t(), binary()}]} | {:error, term()}

  @doc """
  The open Cards of the milestone titled `milestone` of the repo `repo`, each with its title: the Cards of the roadmap
  graph (conductor#302).
  """
  @callback open_cards(repo :: String.t(), milestone :: String.t()) ::
              {:ok, [titled()]} | {:error, term()}

  @doc """
  Every Card of each milestone titled `milestone`, in any repo of the org, open and closed, each with its title and
  whether it is still open: the Cards of the milestone graph of the dependency tray (conductor#476). A milestone is one
  title in the org: each repo that holds Cards of it has a milestone of that title (conductor#483).
  """
  @callback milestone_cards(milestone :: String.t()) :: {:ok, [member()]} | {:error, term()}

  @typedoc "An open Card on the Board: its title, and the title of its milestone, nil for none (conductor#465)."
  @type board_card :: %{card: card(), title: String.t(), milestone: String.t() | nil}

  @doc """
  The open Cards in the column titled `column` of the Board, in any repo of the org, each with its title and the title
  of its milestone: the Cards of the dependency tray (conductor#465).
  """
  @callback open_cards_in(column :: String.t()) :: {:ok, [board_card()]} | {:error, term()}

  @typedoc """
  A milestone of a repo: its id, its title, its description, its state (`"open"` or `"closed"`), the address of its
  page, and how many of its Cards are open and closed (conductor#302, conductor#425).
  """
  @type milestone :: %{
          id: pos_integer(),
          title: String.t(),
          description: String.t(),
          state: String.t(),
          url: String.t(),
          open: non_neg_integer(),
          closed: non_neg_integer()
        }

  @doc """
  The milestone of the repo `repo` that `title` names by its title or by its id, with its count of open and closed
  Cards (conductor#302).
  """
  @callback milestone(repo :: String.t(), title :: String.t()) ::
              {:ok, milestone()} | {:error, term()}

  @typedoc """
  A milestone of one repo of the org (conductor#485): a milestone of the repo `repo`, with its state (`"open"` or
  `"closed"`) and the time of its close as the host gives it, ISO 8601 text, nil while it is open (conductor#499).
  """
  @type repo_milestone :: %{
          repo: String.t(),
          id: pos_integer(),
          title: String.t(),
          url: String.t(),
          open: non_neg_integer(),
          closed: non_neg_integer(),
          state: String.t(),
          closed_at: String.t() | nil
        }

  @doc """
  Each milestone of each repo of the org, open and closed, with its id and the address of its page: the rows of the
  Milestones panel (conductor#485) and of the Shipped panel (conductor#499) of the Progress page. A milestone is one
  title in the org (conductor#483), so one title may come once for each repo that holds it.
  """
  @callback milestones() :: {:ok, [repo_milestone()]} | {:error, term()}

  @doc "Closes the milestone of `repo` with the id `id` (conductor#425)."
  @callback close_milestone(repo :: String.t(), id :: pos_integer()) :: :ok | {:error, term()}

  @doc "The Cards that the Card waits on: the dependencies of its issue, open or closed, in any repo (conductor#73)."
  @callback blockers(card()) :: {:ok, [blocker()]} | {:error, term()}

  @doc """
  Makes the Card wait on the Card `blocker`, as `blockers/1` names it (conductor#338). A pair that is linked already
  gives `:ok` and changes nothing.
  """
  @callback link_blocker(card(), blocker :: card()) :: :ok | {:error, term()}

  @doc """
  Ends the wait of the Card on the Card `blocker`, as `blockers/1` names it (conductor#338). A pair that is not linked
  gives `:ok` and changes nothing.
  """
  @callback unlink_blocker(card(), blocker :: card()) :: :ok | {:error, term()}

  @typedoc "Where a Card is on the Board: its column (nil for none), and the time it entered that column (nil for unknown)."
  @type place :: %{column: String.t() | nil, since: String.t() | nil}

  @doc """
  The Board column of the Card and the time it entered that column (conductor#122): the `blocked` Stop of a Card that
  waits on it names both. A Card in no column of the Board gives the column nil.
  """
  @callback column_since(card()) :: {:ok, place()} | {:error, term()}

  @typedoc """
  One pull request that the Git host merged (conductor#581): the Card that its body closes, the time of the merge as
  the Git host writes it (RFC 3339), and the commit that the merge made on master (nil when the host names none).
  The merge budget reads two more fields (conductor#537). `green_at` is the time CI turned green on its head, in Unix
  seconds (nil for none). `labels` are the names of the labels of its Card (nil when the host did not read the Card).
  A Git host may leave them out.
  """
  @type merged :: %{
          required(:card) => card(),
          required(:merged_at) => String.t(),
          required(:merge_commit) => String.t() | nil,
          optional(:green_at) => integer() | nil,
          optional(:labels) => [String.t()] | nil
        }

  @doc """
  Each merged pull request of the org that the Git host updated from `since` on, an RFC 3339 time (conductor#581). A
  merge updates its pull request, so each merge from `since` on is in the list. A pull request that the Git host merged
  earlier and updated later is in it too. The Measures Sensor keeps the merges of its period. A pull request whose
  body names no Card counts in no measure, so it is left out.
  """
  @callback merged_since(since :: String.t()) :: {:ok, [merged()]} | {:error, term()}

  @typedoc "A text that a session wrote on the Git host, with no writer mark, and the time of its writing in Unix seconds."
  @type written :: %{at: integer(), text: String.t()}

  @doc """
  Each Card body and each comment of the org that the TechLead or an Engineer wrote, and that the Git host updated from
  `since` on, an RFC 3339 time (conductor#596). A text written earlier and updated later is in the list too: `texts/2`
  keeps those written in its period. The text is the one that stands now. The Adapter knows the writer by the writer
  mark `from=tech-lead` or `from=engineer` at the start or the end of the text. It leaves out a text with no such mark,
  such as a comment of Conductor.
  """
  @callback texts(since :: String.t()) :: {:ok, [written()]} | {:error, term()}
  @optional_callbacks texts: 1

  @doc """
  The checks that the commit or branch `ref` of the repo `repo` requires of a pull request that changes `files`
  (conductor#122): the name of each job of its CI files that runs on that pull request, as the Git host names its
  status. A job whose path filter the files do not match is left out (conductor#449); `:unknown` files keep every job.
  A repo with no CI files gives none.
  """
  @callback required_checks(
              repo :: String.t(),
              ref :: String.t(),
              files :: [String.t()] | :unknown
            ) ::
              {:ok, [String.t()]} | {:error, term()}

  @doc """
  The file at `path` on the branch `branch` of the repo `repo` (conductor#73): `""` and nil when the branch or the file
  is missing.
  """
  @callback file(repo :: String.t(), branch :: String.t(), path :: String.t()) ::
              {:ok, file()} | {:error, term()}

  @doc """
  Writes `text` to the file at `path` on the branch `branch` of the repo `repo`, in one commit with the message
  `message`, with no pull request (conductor#161). It makes the branch from master when the repo lacks it.
  """
  @callback write_file(
              repo :: String.t(),
              branch :: String.t(),
              path :: String.t(),
              text :: String.t(),
              message :: String.t()
            ) ::
              :ok | {:error, term()}

  @doc "The files of the commit or branch `ref` of `repo`, each `{path, text}`."
  @spec archive(String.t(), String.t()) :: {:ok, [{String.t(), binary()}]} | {:error, term()}
  def archive(repo, ref), do: host().archive(repo, ref)

  @doc "The open Cards of the milestone titled `milestone` of `repo`, each with its title."
  @spec open_cards(String.t(), String.t()) :: {:ok, [titled()]} | {:error, term()}
  def open_cards(repo, milestone), do: host().open_cards(repo, milestone)

  @doc """
  Every Card of each milestone titled `milestone`, in any repo of the org, open and closed, each with its title
  (conductor#476, conductor#483).
  """
  @spec milestone_cards(String.t()) :: {:ok, [member()]} | {:error, term()}
  def milestone_cards(milestone), do: host().milestone_cards(milestone)

  @doc "The open Cards in the column titled `column` of the Board, each with its title and its milestone's title."
  @spec open_cards_in(String.t()) :: {:ok, [board_card()]} | {:error, term()}
  def open_cards_in(column), do: host().open_cards_in(column)

  @doc "The milestone of `repo` that `title` names by its title or by its id, with its count of open and closed Cards."
  @spec milestone(String.t(), String.t()) :: {:ok, milestone()} | {:error, term()}
  def milestone(repo, title), do: host().milestone(repo, title)

  @doc "Each milestone of each repo of the org, open and closed, with its id and the address of its page."
  @spec milestones() :: {:ok, [repo_milestone()]} | {:error, term()}
  def milestones, do: host().milestones()

  @doc "Closes the milestone of `repo` with the id `id`."
  @spec close_milestone(String.t(), pos_integer()) :: :ok | {:error, term()}
  def close_milestone(repo, id), do: host().close_milestone(repo, id)

  @doc "The Cards that the Card waits on, open or closed."
  @spec blockers(card()) :: {:ok, [blocker()]} | {:error, term()}
  def blockers(card), do: host().blockers(card)

  @doc "Makes the Card wait on `blocker`; a pair that is linked already changes nothing."
  @spec link_blocker(card(), card()) :: :ok | {:error, term()}
  def link_blocker(card, blocker), do: host().link_blocker(card, blocker)

  @doc "Ends the wait of the Card on `blocker`; a pair that is not linked changes nothing."
  @spec unlink_blocker(card(), card()) :: :ok | {:error, term()}
  def unlink_blocker(card, blocker), do: host().unlink_blocker(card, blocker)

  @doc "The Board column of the Card, and the time it entered that column."
  @spec column_since(card()) :: {:ok, place()} | {:error, term()}
  def column_since(card), do: host().column_since(card)

  # The most items that `read_each/2` reads at the same time.
  @reads_at_once 8

  @doc """
  Reads each item of `items` with `read`, at most 8 at the same time (conductor#722): the results in the order of
  `items`, or the error of the first item, in that order, whose read failed. An error stops the reads that still go,
  and a read that raises crashes the caller. It has no time limit of its own: the caller's limit ends it.

      iex> Conductor.Adapters.GitHost.read_each([1, 2, 3], &{:ok, &1 * 10})
      {:ok, [10, 20, 30]}
      iex> Conductor.Adapters.GitHost.read_each([1, 2, 3], &if(&1 == 1, do: {:ok, &1}, else: {:error, &1}))
      {:error, 2}
  """
  @spec read_each([item], (item -> {:ok, result} | {:error, term()})) ::
          {:ok, [result]} | {:error, term()}
        when item: term(), result: term()
  def read_each(items, read) do
    items
    |> Task.async_stream(read, max_concurrency: @reads_at_once, timeout: :infinity)
    |> Enum.reduce_while([], fn
      {:ok, {:ok, result}}, results -> {:cont, [result | results]}
      {:ok, {:error, reason}}, _results -> {:halt, {:error, reason}}
    end)
    |> case do
      {:error, reason} -> {:error, reason}
      results -> {:ok, Enum.reverse(results)}
    end
  end

  @doc "Each merged pull request of the org that the Git host updated from `since` on."
  @spec merged_since(String.t()) :: {:ok, [merged()]} | {:error, term()}
  def merged_since(since), do: host().merged_since(since)

  @doc """
  Each Card body and comment that the TechLead or an Engineer wrote from `from` (included) to `to` (excluded)
  (conductor#596). The time of a text is the time of its writing, and the Git host changes it at no later edit. So
  Conductor does not count the body of an old Card again after a move or a comment.
  """
  @spec texts(DateTime.t(), DateTime.t()) :: {:ok, [written()]} | {:error, term()}
  def texts(from, to) do
    with {:ok, texts} <- host().texts(DateTime.to_iso8601(from)) do
      {from, to} = {DateTime.to_unix(from), DateTime.to_unix(to)}
      {:ok, Enum.filter(texts, &(&1.at >= from and &1.at < to))}
    end
  end

  @doc "The checks that `ref` of `repo` requires of a pull request."
  @spec required_checks(String.t(), String.t(), [String.t()] | :unknown) ::
          {:ok, [String.t()]} | {:error, term()}
  def required_checks(repo, ref, files), do: host().required_checks(repo, ref, files)

  @doc "The file at `path` on `branch` of `repo`."
  @spec file(String.t(), String.t(), String.t()) :: {:ok, file()} | {:error, term()}
  def file(repo, branch, path), do: host().file(repo, branch, path)

  @doc "Writes `text` to the file at `path` on `branch` of `repo`, and makes the branch from master when it is missing."
  @spec write_file(String.t(), String.t(), String.t(), String.t(), String.t()) ::
          :ok | {:error, term()}
  def write_file(repo, branch, path, text, message),
    do: host().write_file(repo, branch, path, text, message)

  @doc "Posts the result of the Check `check` on the commit `head` of the Card's repo, as the status `conductor/<check>`."
  @spec post_status(card(), String.t(), String.t(), check_result()) :: :ok | {:error, term()}
  def post_status(card, head, check, result), do: host().post_status(card, head, check, result)

  @doc "The text and the label names of the Card."
  @spec card(card()) :: {:ok, card_text()} | {:error, term()}
  def card(card), do: host().card(card)

  @doc "The address of the Card's page, the form that the Owner opens from any device."
  @spec card_link(card()) :: String.t()
  def card_link(card), do: host().card_link(card)

  @doc "The paths of the files that pull request `number` of the Card's repo changes."
  @spec changed_files(card(), pos_integer()) :: {:ok, [String.t()]} | {:error, term()}
  def changed_files(card, number), do: host().changed_files(card, number)

  @doc "Writes the comment `body` on the Card."
  @spec add_comment(card(), String.t()) :: :ok | {:error, term()}
  def add_comment(card, body), do: host().add_comment(card, body)

  @doc """
  Writes the marker comment `text` on the Card with Conductor's signature (`MarkerSignature.sign/2`, conductor#760).
  Each Command that writes a marker which becomes a Fact calls it, with a marker that Conductor built itself.
  """
  @spec add_marker(card(), String.t()) :: :ok | {:error, term()}
  def add_marker(card, text), do: add_comment(card, MarkerSignature.sign(card, text))

  @doc """
  The markers of the Card that Conductor signed, and the id of each comment with a marker and no valid signature
  (`MarkerSignature.read/3`, conductor#760). It is the only reader of the markers that become a Fact. It asks for the
  comments of Conductor's own account only when the Card holds an old comment with no signature.
  """
  @spec markers(card()) :: {:ok, MarkerSignature.markers()} | {:error, term()}
  def markers(card) do
    with {:ok, comments} <- discussion(card, nil),
         {:ok, own} <-
           if(Enum.any?(comments, &MarkerSignature.old?/1), do: comments(card), else: {:ok, []}),
         do: {:ok, MarkerSignature.read(card, comments, own)}
  end

  @doc "The text of each comment that Conductor's own account wrote on the Card, oldest first."
  @spec comments(card()) :: {:ok, [String.t()]} | {:error, term()}
  def comments(card), do: host().comments(card)

  @doc "Each comment on the Card, then on its pull request numbered `number`, of any account."
  @spec discussion(card(), pos_integer() | nil) :: {:ok, [comment()]} | {:error, term()}
  def discussion(card, number), do: host().discussion(card, number)

  @doc "The diff of pull request `number` of the Card's repo."
  @spec diff(card(), pos_integer()) :: {:ok, String.t()} | {:error, term()}
  def diff(card, number), do: host().diff(card, number)

  @doc "The pull request of the Card, or nil."
  @spec pull_request(card()) :: {:ok, pull_request() | nil} | {:error, term()}
  def pull_request(card), do: host().pull_request(card)

  @doc "The statuses on the merge commit `commit` of the Card's repo, but Conductor's own (conductor#514)."
  @spec merge_statuses(card(), String.t()) :: {:ok, merge_statuses()} | {:error, term()}
  def merge_statuses(card, commit), do: host().merge_statuses(card, commit)

  @doc "The log of each CI job that failed on the commit `commit` of the Card's repo (conductor#341)."
  @spec failed_job_logs(card(), String.t()) :: {:ok, [job_log()]} | {:error, term()}
  def failed_job_logs(card, commit), do: host().failed_job_logs(card, commit)

  @doc "The log of the failed CI job `job` of the Card's repo (conductor#737)."
  @spec job_log(card(), red_job()) :: {:ok, String.t()} | {:error, term()}
  def job_log(card, job), do: host().job_log(card, job)

  @doc "Runs of CI of each repo of the org: the newest ones, and those after the `held` newest ones (conductor#670)."
  @spec ci_runs(%{String.t() => pos_integer()}) :: {:ok, [ci_run()]} | {:error, term()}
  def ci_runs(held), do: host().ci_runs(held)

  @doc "The jobs of the run `run` of CI (conductor#670)."
  @spec ci_jobs(ci_run()) :: {:ok, [ci_job()]} | {:error, term()}
  def ci_jobs(run), do: host().ci_jobs(run)

  @doc "The name of the workflow of `file`, and the jobs that each of its jobs needs (conductor#670)."
  @spec ci_workflow(ci_file()) :: {:ok, ci_workflow()} | {:error, term()}
  def ci_workflow(file), do: host().ci_workflow(file)

  @doc "What master and the pull request `number` at `head` changed since the branch last held master (conductor#777)."
  @spec newer_master(card(), pos_integer(), String.t(), String.t()) ::
          {:ok, newer_master()} | {:error, term()}
  def newer_master(card, number, head, master),
    do: host().newer_master(card, number, head, master)

  @doc "The newest commits of master of `repo`, back to the newest one whose CI passed (conductor#777)."
  @spec master_commits(String.t()) :: {:ok, [master_commit()]} | {:error, term()}
  def master_commits(repo), do: host().master_commits(repo)

  @doc ~s(The Board column of the Card, such as `"Build"`: the Board Sensor reads one Card on a webhook, or a Card that left Build and Review.)
  @spec column(card()) :: {:ok, String.t()} | {:error, term()}
  def column(card), do: host().column(card)

  @doc "Merges the Card's pull request at `head`."
  @spec merge(card(), String.t()) :: :ok | {:error, term()}
  def merge(card, head), do: host().merge(card, head)

  @doc "Updates the branch of the Card's open pull request from master; `{:error, {:conflict, reason}}` on a conflict."
  @spec update_branch(card()) :: :ok | {:error, {:conflict, String.t()} | term()}
  def update_branch(card), do: host().update_branch(card)

  @doc "The Cards in `column`, in the Board order, the top Card first (conductor#203)."
  @spec cards_in(String.t()) :: {:ok, [card()]} | {:error, term()}
  def cards_in(column), do: host().cards_in(column)

  @doc "Adds `label` to the Card."
  @spec add_label(card(), String.t()) :: :ok | {:error, term()}
  def add_label(card, label), do: host().add_label(card, label)

  @doc "Removes `label` from the Card."
  @spec remove_label(card(), String.t()) :: :ok | {:error, term()}
  def remove_label(card, label), do: host().remove_label(card, label)

  @doc "Moves the Card into `column`."
  @spec move(card(), String.t()) :: :ok | {:error, term()}
  def move(card, column), do: host().move(card, column)

  @doc "Adds the Card, which is in no column of the Board, to `column`."
  @spec add(card(), String.t()) :: :ok | {:error, term()}
  def add(card, column), do: host().add(card, column)

  defp host, do: Application.fetch_env!(:conductor, :git_host)
end
