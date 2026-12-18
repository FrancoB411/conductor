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
  checks that the repo's CI files require, through it (conductor#122). The FreshStart and TellEngineer Commands read
  the failed CI checks of a red commit through it (`failed_checks/2`, conductor#274), and the Query `ci_log` reads the
  log of each failed job (`failed_job_logs/2`, conductor#341). `add/2` adds one Card that
  is in no column to a column of the Board (conductor#77). Conductor never adds Cards to the Board on its own: only a
  Command that needs its own Card on the Board will add that one Card, to Draft (conductor#49). The MergePullRequest
  and UpdateBranch Commands update a pull request's branch from master through it (`update_branch/1`, conductor#49). The one-time repair of
  conductor#160 (`mix conductor.repair_links`) reads `merged_on_branch/1`, and closes a Card and moves or adds it to
  Done, through it. The one-time cleanup of conductor#390 (`mix conductor.prune_branches`) reads the branches of a repo
  and the branches of its open pull requests, and deletes each branch that master contains, through it.

  Each Git host is one module that implements this behaviour. The config names the one in use
  (`config :conductor, :git_host`): `Conductor.Adapters.GitHost.Gitea` (`git_host/gitea.ex`), which reads and merges
  only the Cards of one Gitea project. The tests of card 4 name the in-memory test GitHost
  (`test/support/adapters/git_host/fake.ex`).
  """

  @typedoc "A Card, named as `<repo>#<number>`."
  @type card :: String.t()

  @typedoc """
  The pull request of a Card: its number, its newest commit, its CI result and whether it is merged. A pull request that
  the Git host does not link to the Card has no number, and `unlinked` names it (conductor#160). `behind` is the newest
  commit of master when the branch lacks it, and nil when the branch has the newest master (conductor#49).

  `title`, `mergeable` (false on a merge conflict with master), `ci_commit` (the commit whose statuses gave `ci`),
  `base` (the newest commit of master) and `reported` (the names of the CI checks that reported a status on `head`)
  serve the Checks of conductor#122. A Git host may leave them out.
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
          optional(:merge_commit) => String.t() | nil
        }

  @typedoc """
  The statuses of a merge commit on master (conductor#514): their combined state (`success`, `failure` or `pending`;
  nil for none), and the name of each red status, such as a smoke test.
  """
  @type merge_statuses :: %{ci: String.t() | nil, failed: [String.t()]}

  @typedoc "A CI check that failed on a commit: its name and the address of its log (conductor#274)."
  @type failed_check :: %{name: String.t(), log: String.t()}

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
  (conductor#470), a Score with its maximum and its Threshold, or `:out_of_budget` for a Check whose outside work ran
  out of its budget.
  """
  @type check_result ::
          :pass
          | :fail
          | :wait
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

  @doc "The paths of the files that the pull request numbered `number` of the Card's repo changes."
  @callback changed_files(card(), number :: pos_integer()) ::
              {:ok, [String.t()]} | {:error, term()}

  @doc "Writes a comment with the text `body` on the Card."
  @callback add_comment(card(), body :: String.t()) :: :ok | {:error, term()}

  @doc """
  The text of each comment on the Card that Conductor's own account wrote, oldest first (conductor#165). A comment of
  any other account, such as an Engineer's, is not in the list, so no Engineer writes a marker that Conductor reads.
  """
  @callback comments(card()) :: {:ok, [String.t()]} | {:error, term()}

  @typedoc """
  One comment on a Card or on its pull request (conductor#57): its id on the Git host, its text, and where it is.
  """
  @type comment :: %{id: pos_integer(), body: String.t(), on: :card | :pull_request}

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
  Each CI check that failed on the commit `commit` of the Card's repo, with the address of its log: the
  checks that make the CI result of `pull_request/1` red (conductor#274). The prompt of red CI names them.
  """
  @callback failed_checks(card(), commit :: String.t()) ::
              {:ok, [failed_check()]} | {:error, term()}

  @doc """
  The log of each CI job that failed on the commit `commit` of the Card's repo, by the name of its check (conductor#341):
  the jobs of `failed_checks/2`. The tool `ci_log` answers the failed lines of each log.
  """
  @callback failed_job_logs(card(), commit :: String.t()) ::
              {:ok, [job_log()]} | {:error, term()}

  @doc """
  The statuses on the merge commit `commit` of the Card's repo, but Conductor's own `conductor/` statuses
  (conductor#514): those of the CI jobs of master and those that a script posts, such as the smoke test of
  `dendral infra apply`. The Check `Shipped` reads them.
  """
  @callback merge_statuses(card(), commit :: String.t()) ::
              {:ok, merge_statuses()} | {:error, term()}

  @doc "The number of the newest merged pull request on the Card's branch, linked or not, or nil (conductor#160)."
  @callback merged_on_branch(card()) :: {:ok, pos_integer() | nil} | {:error, term()}

  @doc "Closes the Card's issue (conductor#160)."
  @callback close(card()) :: :ok | {:error, term()}

  @doc """
  Merges the Card's pull request when its newest commit is still `head`. A refused merge of a branch that lacks the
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

  @doc "The open Cards of the repo `repo` of the org, each with its title (conductor#73)."
  @callback open_cards(repo :: String.t()) :: {:ok, [titled()]} | {:error, term()}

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

  @typedoc "An open milestone of one repo of the org (conductor#485): a milestone of the repo `repo`."
  @type open_milestone :: %{
          repo: String.t(),
          id: pos_integer(),
          title: String.t(),
          url: String.t(),
          open: non_neg_integer(),
          closed: non_neg_integer()
        }

  @doc """
  Each open milestone of each repo of the org, with its id and the address of its page: the rows of the Milestones
  panel of the Progress page (conductor#485). A milestone is one title in the org (conductor#483), so one title may
  come once for each repo that holds it.
  """
  @callback open_milestones() :: {:ok, [open_milestone()]} | {:error, term()}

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

  @typedoc "Who acted on a Card: the login of each move on the Board, oldest first, and the login that merged it (nil for none)."
  @type history :: %{moves: [String.t()], merged_by: String.t() | nil}

  @doc """
  Who moved the Card on the Board, one login for each move, and who merged its pull request (conductor#94): the
  Performance measures count the Owner's moves and merges. A Card with no merged pull request gives `merged_by` nil.
  """
  @callback history(card()) :: {:ok, history()} | {:error, term()}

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

  @typedoc "A branch of a repo: its name and its newest commit (conductor#390)."
  @type branch :: %{name: String.t(), commit: String.t()}

  @doc "Each branch of `repo`, with its newest commit (conductor#390)."
  @callback branches(repo :: String.t()) :: {:ok, [branch()]} | {:error, term()}

  @doc "The name of the head branch of each open pull request of `repo` (conductor#390)."
  @callback open_pull_branches(repo :: String.t()) :: {:ok, [String.t()]} | {:error, term()}

  @doc """
  Deletes the branch `name` of `repo` (conductor#390). Only the one-time cleanup (`mix conductor.prune_branches`)
  calls it, and only for a branch that master contains.
  """
  @callback delete_branch(repo :: String.t(), name :: String.t()) :: :ok | {:error, term()}

  @doc "The files of the commit or branch `ref` of `repo`, each `{path, text}`."
  @spec archive(String.t(), String.t()) :: {:ok, [{String.t(), binary()}]} | {:error, term()}
  def archive(repo, ref), do: host().archive(repo, ref)

  @doc """
  The open Cards of `repo`, each with its title. The repair of conductor#160 (`mix conductor.repair_links`) calls it:
  it reads every open Card of a repo, in any milestone or none.
  """
  @spec open_cards(String.t()) :: {:ok, [titled()]} | {:error, term()}
  def open_cards(repo), do: host().open_cards(repo)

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

  @doc "Each open milestone of each repo of the org, with its id and the address of its page."
  @spec open_milestones() :: {:ok, [open_milestone()]} | {:error, term()}
  def open_milestones, do: host().open_milestones()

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

  @doc "Who moved the Card on the Board, and who merged its pull request."
  @spec history(card()) :: {:ok, history()} | {:error, term()}
  def history(card), do: host().history(card)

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

  @doc "The paths of the files that pull request `number` of the Card's repo changes."
  @spec changed_files(card(), pos_integer()) :: {:ok, [String.t()]} | {:error, term()}
  def changed_files(card, number), do: host().changed_files(card, number)

  @doc "Writes the comment `body` on the Card."
  @spec add_comment(card(), String.t()) :: :ok | {:error, term()}
  def add_comment(card, body), do: host().add_comment(card, body)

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

  @doc "Each CI check that failed on the commit `commit` of the Card's repo, with the address of its log (conductor#274)."
  @spec failed_checks(card(), String.t()) :: {:ok, [failed_check()]} | {:error, term()}
  def failed_checks(card, commit), do: host().failed_checks(card, commit)

  @doc "The log of each CI job that failed on the commit `commit` of the Card's repo (conductor#341)."
  @spec failed_job_logs(card(), String.t()) :: {:ok, [job_log()]} | {:error, term()}
  def failed_job_logs(card, commit), do: host().failed_job_logs(card, commit)

  @doc "The number of the newest merged pull request on the Card's branch, or nil."
  @spec merged_on_branch(card()) :: {:ok, pos_integer() | nil} | {:error, term()}
  def merged_on_branch(card), do: host().merged_on_branch(card)

  @doc "Closes the Card's issue."
  @spec close(card()) :: :ok | {:error, term()}
  def close(card), do: host().close(card)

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

  @doc "Each branch of `repo`, with its newest commit."
  @spec branches(String.t()) :: {:ok, [branch()]} | {:error, term()}
  def branches(repo), do: host().branches(repo)

  @doc "The name of the head branch of each open pull request of `repo`."
  @spec open_pull_branches(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def open_pull_branches(repo), do: host().open_pull_branches(repo)

  @doc "Deletes the branch `name` of `repo`."
  @spec delete_branch(String.t(), String.t()) :: :ok | {:error, term()}
  def delete_branch(repo, name), do: host().delete_branch(repo, name)

  defp host, do: Application.fetch_env!(:conductor, :git_host)
end
