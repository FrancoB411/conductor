defmodule Conductor.Core.Stops do
  @moduledoc """
  The Rules that give a Card's Stop its Cause, and the changes to the Card's open Stop at each Clock Fact (conductor#53;
  docs/decisions/0026-record-stops-before-checks.md). The functions are pure: the StateKeeper builds the view of each
  Card, and writes the changes in the `stops` table.

  A Stop is one span of time in which a Card does not move, with one Cause. The Cause is one of the budget keys in config
  (`config :conductor, Conductor.Core.Stops, budgets:`, conductor#536), the one list of Causes: a Stop with any other
  Cause cannot start. The first Rule that matches gives it:

  1. The Card's work is over (`over`, from `Conductor.Core.Work.over/2`: Done, off the Board, not open in the
     StateKeeper, or its issue closed in any column), its session runs, and the `stop_engineer` Command that asks the
     session to end is done (`ending?`, conductor#491): `session-not-ended`. The same rule makes the next Poller pass
     pick that Command (conductor#464). Until its result is in, Conductor still ends the session, so the Card has no
     Stop. The Rule comes before
     the check of the hooks, so an Engineer with no hooks gets it too (conductor#171). A Card whose work is over and
     that has no session is not stopped, in any column: no Rule below gives it a Cause, so such a Card ends its Stop,
     and the Progress page shows only Cards that can still move (conductor#382).
  2. The Owner moved the Card into Build or Review, and it waits on an open blocker, so it stays in Draft: its walk
     stops at `NoBlockers` (conductor#122): `blocked`. Its text names each blocker, its column and its days there, and says
     "it waits on the Owner" for a blocker in Draft. It comes before `spec-invalid`, as `NoBlockers` comes before
     `SpecValid` in the walk.
  3. The Owner moved the Card into Build or Review, and its text breaks a syntactic rule, so it stays in Draft: its
     walk stops at `SpecValid` (conductor#199): `spec-invalid`. Its text names each broken rule. It waits on the TechLead, and
     becomes a Delay past its budget, so the Owner sees a Card that waits too long (conductor#122).
  4. A Card in Draft is not stopped: it waits for the Owner's move into Build.
  5. The AI Coding Tool's own guard refused a call that the Card names, and the Engineer is stuck on it: the refusal is
     its newest hook, or it ended its turn right after the refusal (`Conductor.Core.Stops.Known.stuck/2`,
     conductor#512): `guard-refused` (conductor#222). No setting of Conductor lifts such a refusal, so a person decides.
     Each later hook of the Engineer moves past the refusal, so the Card's state comes from the current Facts. Its text
     quotes the refusal and the Card's line (`Conductor.Core.Refusals`).
  6. A Command of the Card failed, and Oban runs it again, or Oban stopped it after its 3 tries (conductor#309):
     `conductor-error`. Its text names the Command, its tries and its last error, with each secret removed
     (`Conductor.Core.FailedCommands`, conductor#284), and changes when they change. The view of the Card gives that
     text. A newer start or restart of the Card's Engineer, or a newer push, supersedes the failed Command
     (conductor#649): the Card then has no `conductor-error` of it.
  6a. The Engineer's session lost its Claude login (`logged_out`, conductor#564): `logged-out`, from the end of the
     turn that failed. Conductor ends it once: the Stop shows, and the CommandPicker restarts the Engineer, whose start
     writes the login again (`ender/1`). The prompt of the new session ends the Stop. A login that fails again after
     that restart (`acted` is a `restart_engineer` that is done) waits on the TechLead: Conductor's own login is out of
     date, so no restart helps. It comes before Rule 6b, so the restart that Conductor queues keeps the Stop open.
  6b. Conductor acts (conductor#492): a Command that moves the Card is queued or runs (`acting`; the list is
     `StateKeeper.StopTable`'s). It takes the place of the Cause that the Rules below give, so the Card has no Stop
     until the Command's result comes. Past the acting budget (`acting_budget`, 10 minutes) the Command hangs:
     `conductor-error` from the end of the budget, whose text names the Command. A Card that moves keeps its own
     state and time, and an open dialog of the Engineer stays the Owner's `owner-decision`.
  6c. The Card is in Build, and the newest turn of its Engineer ended on an API error, such as `rate_limit`
     (`EngineerState.api_error?/1`, conductor#746): `tech-lead-decision`, from the end of that turn. Its text names the
     error, also when the Engineer has an open question. It comes before the Rules of CI, of the queues and of the
     background jobs: whatever they wait on, the Engineer did not finish its turn. The next prompt ends the Stop.
  7. The code review of the Card's newest commit still blocks after the last fix try: its walk stops at
     `CodeReviewPassed` with Fail: `tech-lead-decision` (conductor#165, conductor#650). The TechLead reads the review
     and decides. An Irreversible Card with no grant of its merge stops its walk at `Reversible` with Wait, in Build:
     `owner-decision`, the Owner's own approval (conductor#652).
  8. The Card is in Review, its CI is green, and it has or had the label `change/irreversible` (conductor#759) with no
     grant of its merge: `owner-decision` from the green CI. Only the Owner approves the merge of an irreversible Card,
     so it gets no merge budget (conductor#94, conductor#652).
  9. The Card is in Review, its CI is green, and nobody merged it within the merge budget: `merge-not-run`. A merge
     that Conductor ran comes first (`merged?`, conductor#491): the Card then waits on nothing, before the GitHost
     Sensor reads the merge, and has no `merge-not-run`, `owner-decision` or `no-reason` Stop. The job queue holds the
     merge, so a restart keeps it (conductor#545). The merge
     budget is the 90th percentile of the time from green CI to merge over the last 100 merges of reversible pull
     requests, and 10 minutes until 20 merges exist (`merge_budget/1`, conductor#94). It counts from the green CI.
     Before the Measures Sensor reads the merges
     from Gitea, the budget is unknown: the Card keeps an open `merge-not-run` Stop and starts none (conductor#537).
  9a. The Card is in Build, no Engineer runs on it, and its Engineer keeps dying: the sessions of its newest 4 starts
     each came from Conductor, and the first 3 ended within 30 minutes of their start (`dying?`, from
     `Conductor.Core.Events.BuildQueue.waiting/3`, conductor#654): `engineer-keeps-dying`. The Build queue holds it no
     more, so Conductor starts it no more. The TechLead reads why and restarts the Engineer, which begins the count
     again.
  10. The Engineer of a Card in Build starts (`started`, conductor#472, conductor#533). The Build queue does not hold
     the Card. Its newest completed Command that moves it is a `start_engineer` or a `restart_engineer`. No `Engineers`
     Fact names the session yet, or the session sent no hook yet. The start budget (`start_budget`, 5 minutes) runs
     from the insert time of that start job. Within the budget the Card is not stopped: the Engineer starts. Past it,
     the Card waits on the TechLead, who restarts the Engineer: `engineer-not-started`, from the end of the budget.
     Oban's jobs table keeps the insert time, so a restart of Conductor keeps the end of the budget. A start that Oban
     still holds is Rule 6b.
  11. The Engineer works: not stopped.
  12. The Engineer has a dialog open: `owner-decision`, the Owner's approval of a permission dialog. The tool policy
     refuses an Engineer's question dialog (`ask_with_comment`, conductor#650), so no dialog asks the TechLead. Its
     words do not count: an idle Engineer that asks in plain text gets the Cause of the Rules below (conductor#94).
  12a. The Card is in Build, its Engineer is idle, and the newest comment on the Card is the Engineer's question
     (`question`, a comment marked `from=engineer question`, conductor#650): `tech-lead-decision`. Its text quotes the
     question, so the TechLead's to-do list holds it. The TechLead's answer is a newer comment: it ends the Stop, and
     NotifyEngineer types it into the session between turns.
  13. The Card is in Build, no Engineer runs on it, and the Build queue holds it: it waits its turn while the Engineer
     limit is full (`Conductor.Core.Events.BuildQueue`, conductor#359): `engineer-waiting`. The Cause has no budget, so
     it is no Delay: the wait is the design of the Engineer limit, and no person must act. Its text names its place in
     the build queue (`place`, the count of the Cards ahead of it, conductor#575): "next" or "2 ahead in the build
     queue". The text changes when the place changes.
  13a. The Card is in Build, its Engineer is idle or ended, and it waits its turn in the merge queue of its repo: a green
     branch behind master with other Cards ahead of it (`queued`, the count of those Cards; `merging` of
     `Conductor.Core.Events.BuildQueue`, conductor#548): `merge-waiting`. Its walk stops at MasterCurrent, after its
     code review passed (conductor#630). Its text names its place, "2 ahead in the
     queue", and changes when the place changes. The Cause has no budget, so it is no Delay: the merge queue ends it, and
     no person must act. The head of the order has none ahead: Conductor updates its branch, so it waits on Conductor's
     next Command (Rule 18).
  14. The Card is in Build, the Engineer is idle, and the Card's branch has an open pull request that the Git host does
     not link to the Card: `pull-request-unlinked` (conductor#160). Its text names the pull request and the form that
     links it, `Closes #<n>`.
  15. The Engineer is idle, and its walk stops at `RequiredChecksReported`: a check that master requires has no
     status on the newest commit (`unreported`, conductor#122): `ci-running`. The time "No CI started after" runs from
     the later of the Git host's time of the newest push (conductor#533) and the newest end of a required check, and
     not while a required check runs (`unreported/3`, conductor#673). When it passes, a new `ci-running` Stop starts. Its text
     names each check with no status. Past that time no CI ends the Stop, so it needs the TechLead (`needs_action?/1`,
     conductor#516).
  16. The Engineer is idle, and its walk stops at `CIEnded`, as CI runs: `ci-running`; at `CIGreen`, as CI is red:
     `ci-failed`. When the log of each failed job of the newest commit names an Owner step (`owner_step`, a line that
     starts with `OWNER STEP:`, conductor#674), the red CI waits on the Owner: `owner-decision`, whose text names each
     step. Green CI on the newest commit ends it. A pull request whose newest commit has no CI status yet, such as the new commit of an
     `update_branch`, waits on CI too: `ci-running` (conductor#496).
     A `ci-running` Stop belongs to one push (conductor#747). It stays open while the walk stops at a Check of CI and
     no newer push came (`pushed_at`): a turn of the Engineer or a Command within the acting budget does not end it. It
     ends at the time of a newer push, and the wait on the new CI is a second Stop. Else CI ends it, at the Clock Fact
     that first shows that end. A Stop past "No CI started after" (Rule 15) follows the Engineer as each other Stop.
  17. The Card is in Build, its Engineer is idle, and the Card has no pull request and no CI: `tech-lead-decision`
     (conductor#121, conductor#650). Only a person moves such a Card on, whatever the Engineer's words, such as "I'm
     blocked: a person must change AGENTS.md", and the TechLead reads it first. An idle Engineer whose own background
     job still runs (`jobs`, conductor#492) waits on that job: its Card gets no `tech-lead-decision` from this Rule and
     no Stop from Rule 18.
  17a. The Card is in Build, its Engineer is idle, and its walk stops at a Check that only the Engineer ends
     (`Known.engineer_act/2`, conductor#794): `tech-lead-decision`. The Check is `NotDraft`, a pull request that is
     still a draft, or `NoShortcuts` with Fail, a shortcut tag that stays. No Command of Conductor ends either wait, so
     the TechLead tells the Engineer to go on. Its text names the pull request and the act. While the Engineer works
     the Card has no Stop (Rule 11), and with no Engineer it waits on Conductor, which starts one (Rule 18).
  18. Nothing above matches: the Card waits on Conductor's next Command (conductor#492), such as the move into Review
     after the Engineer's last push, the Fresh Start after a failed code review, or the start of the Engineer after a
     move into Build (conductor#496). Within the acting budget it has no Stop; past it Conductor has a bug:
     `conductor-error` from the end of the budget, a Delay that the TechLead acts on. The budget runs from the latest of
     the start of the Card's state and its newest done Command that moves it (`acted`, from the job queue, so a restart
     keeps it: conductor#545), and the Clock Fact that first shows the wait (conductor#649): the end of the Card's
     newest Stop, or this Clock Fact when the Card leaves an open Stop of another Cause than `conductor-error`. So a
     cleared blocker gives no `conductor-error` from an old Command. A view with none of them has no Stop. Its text
     names that Command and its time (conductor#496). So no Card state falls to `no-reason`: it is no Cause, and only
     its words and its pill stay, for the Stops that it gave before (conductor#536). A Fact that the StateKeeper did
     not read yet is unknown (conductor#491): the Build queue before the first one (`waiting?`), or the required checks
     of an older commit (`unreported`). Then the Card keeps its open Stop and starts none, as a Cause would claim what
     nobody read.

  `Conductor.Core.Stops.Known` holds the parts of Rules 1, 9, 17 and 18 that read the finished Commands, the unknown
  Facts and the background jobs, and that name the Card that no Rule names, so Lean proves their laws
  (`test/laws/support/stops_laws.ex`). It also gives the Cause of the Check that stops the walk (`Known.waits_on/2`,
  conductor#531), which Rules 2, 3, 7, 15 and 16 read: the walk names that Check, so no Rule works out the reason
  again from the raw Facts.

  A new Stop never starts before the end of the Card's newest ended Stop (`ended_at`), so no two Stops of a Card
  overlap (conductor#492). Each time of a Stop comes from Gitea, the job queue or the Engineer's hooks, so a restart
  gives the same Stops (conductor#545). A `guard-refused` Stop ends at the Clock Fact after the hook that moves past its refusal,
  ended by the Engineer (conductor#512).

  The state of the Engineer comes from the hooks of its session (`Conductor.Core.EngineerState.state/1`, conductor#121,
  conductor#536): it works after a prompt or a tool call, it is idle after the end of its turn, also on an API error, and it
  asks while a dialog is open. An Engineer whose session sent no hook that sets its state gives no Stop from Rule 11 on while it starts (Rule 10), and
  `engineer-not-started` after the start budget.

  Each Stop names the one Actor who ends it (`ender/1`, `Known.ender/2`, conductor#650), and only that Actor hears of
  it: the words of its Cause, the to-do lists and the Owner's email read only the ender.

  Each Cause has a time budget (`@budgets`, from config, conductor#83). A Stop that passes its time budget is a Delay.
  A Delay of a Stop that the Owner ends alerts the Owner; each other Delay stays on the TechLead's list, which a
  machine's Delay then needs action on (`needs_action?/1`). The comment of the Delay names who acts (conductor#275). A
  `session-not-ended` Stop, an `engineer-waiting` Stop and a `merge-waiting` Stop have no budget, so
  they never become a Delay: only the TechLead's to-do list shows them. At each Clock Fact, `notices/3` tells what the Owner must see of a Card's open Stop:
  it shows once it has lasted 2 minutes, so a short Stop shows nothing; it becomes a Delay once; and its end shows when
  it was shown or delayed. The Progress page shows the state of each Card (conductor#182), and `alert/1` gives the
  message of a Delay to the Owner, which quotes the text of a `conductor-error` Stop and of a `blocked` Stop, whose text names its blockers.
  """

  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.OwnerTime
  alias Conductor.Core.Refusals
  alias Conductor.Core.Stops.Known

  # The time budget of each Cause in seconds, or nil for none (`config :conductor, Conductor.Core.Stops, budgets:`).
  # merge-not-run starts once the merge budget after the green CI passed, so its own budget is 0: it is a Delay at once.
  @budgets Application.compile_env!(:conductor, [__MODULE__, :budgets])

  # The Causes: each budget key is one Cause (conductor#536).
  @causes Map.keys(@budgets)

  # The seconds that an Engineer may take from its start to its first hook (conductor#472;
  # `config :conductor, Conductor.Core.Stops, start_budget:`).
  @start_budget Application.compile_env!(:conductor, [__MODULE__, :start_budget])

  # The seconds that a Command of a Card may stay in flight, and that a Card may wait on Conductor's next Command,
  # before it is a `conductor-error` (conductor#492; `config :conductor, Conductor.Core.Stops, acting_budget:`).
  @acting_budget Application.compile_env!(:conductor, [__MODULE__, :acting_budget])

  # The merge budget in seconds until 20 merges exist, and the newest merges of reversible pull requests it reads.
  @default_merge_budget 600
  @min_merges 20
  @max_merges 100
  @merge_percentile 90

  # The short word and the kind of each status pill of the Engineers panel (conductor#453), in the order of the status
  # table of the approved mockup (test/visual/designs/progress-lanes.html): each Cause, and each state of a Card that
  # no Stop holds. The kind sets the color: moving, waiting on a machine, waiting on a person, something broke, not
  # running. The last field holds the words of each Cause, as the Progress page and the to-do lists show them
  # (conductor#536); nil for a state that is no Cause.
  @pills [
    {:working, "Working", :moving, nil},
    {"ci-running", "CI", :machine, "waiting on CI"},
    {"merge-not-run", "Merging", :machine, "waiting on the merge"},
    {"merge-waiting", "Queued", :machine, "waiting to merge"},
    {"engineer-waiting", "On deck", :machine, "waiting for an Engineer"},
    {"owner-decision", "Owner", :person, "waiting on the Owner"},
    # An Engineer's question, a spent code review, or a Card with no pull request: the TechLead decides (conductor#650).
    {"tech-lead-decision", "TechLead", :person, "waiting on the TechLead"},
    {"blocked", "Blocked", :person, "waiting on a blocker"},
    {"pull-request-unlinked", "No PR", :person, "pull request not linked"},
    # Words and a pill, but no budget: an item of the TechLead's to-do list that the TechLead did not see is no Stop.
    {"not-acknowledged", "Unseen", :person, "not seen by the TechLead"},
    {"ci-failed", "CI red", :broke, "CI failed"},
    {"guard-refused", "Guard", :broke, "refused by the AI Coding Tool's guard"},
    {"spec-invalid", "Spec", :broke, "Card spec invalid"},
    {:asking, "Asking", :person, nil},
    {:idle, "Idle", :not_running, nil},
    {"logged-out", "Logged out", :broke, "logged out"},
    {"conductor-error", "Error", :broke, "Conductor error"},
    {"engineer-not-started", "No start", :broke, "Engineer did not start"},
    # An Engineer that keeps dying soon after its start: Conductor starts it no more (conductor#654).
    {"engineer-keeps-dying", "Dying", :broke, "Engineer keeps dying"},
    # No Cause since conductor#492: the words and the pill of the Stops that it gave before.
    {"no-reason", "Stopped", :not_running, "stopped"},
    {"session-not-ended", "Ended", :not_running, "session not ended"},
    {:draft, "Draft", :not_running, nil},
    {:done, "Done", :not_running, nil},
    # A merged Card, by the result of its Check Shipped (conductor#514): its smoke tests on master have not reported
    # yet, or they passed. They come after the mockup's table, which has no row for them.
    {:deploying, "Deploying", :machine, nil},
    {:shipped, "Shipped", :not_running, nil}
  ]
  # The words of each ender (`Known.ender/2`, conductor#650).
  @acts %{
    "owner" => "the Owner",
    "tech-lead" => "the TechLead",
    "ci" => "CI",
    "build-queue" => "the Build queue",
    "conductor" => "Conductor",
    "blocker" => "the blocker"
  }

  @pill_of Map.new(@pills, fn {state, word, kind, _words} -> {state, {word, kind}} end)
  @words_of for {cause, _word, _kind, words} <- @pills,
                words != nil,
                into: %{},
                do: {cause, words}

  # The Causes of a walk that waits on a person's decision (`Known.waits_on/2`): the TechLead's, of a spent code review
  # (conductor#650), and the Owner's, of an Irreversible merge with no grant (conductor#652).
  @decisions ["tech-lead-decision", "owner-decision"]

  # The start of the text of a `ci-running` Stop past "No CI started after" (conductor#122): its wait passed.
  @no_ci_started "No CI started on commit "

  # The start of the text of a `logged-out` Stop after Conductor's restart (conductor#564): the TechLead must act.
  @login_again "The Engineer's Claude login failed again after Conductor restarted the Engineer"

  # The words of the text of a `blocked` Stop for a blocker in no column of the Board (conductor#695): the TechLead must
  # act, as no move of such a blocker can end the Stop.
  @no_column ", in no column of the Board"

  # The time after which a Stop shows, in seconds: a shorter Stop gives no notice.
  @shown_after 120

  # The longest text that a Stop keeps, so a row stays small.
  @text_length 4000

  @typedoc """
  What the StateKeeper knows of one Card at a Clock Fact. nil means none, unless a line says otherwise.

  - `stage`: its Stage. nil for a Card that the StateKeeper has no Facts of.
  - `over`: why its work is over (`Conductor.Core.Work.over/2`, conductor#464). The same rule makes the Poller pass
    stop the Card's Engineer. nil while the work goes on.
  - `ci`: its CI result.
  - `pull`: the number of its pull request.
  - `pushed_at`: the Git host's time of the newest push to its open pull request (conductor#747).
  - `unlinked`: the open pull request on its branch that the Git host does not link to it, with the Card.
  - `engineer`: the Engineer of its running session.
  - `green_since`: the time since its pull request is green in Review.
  - `conductor_error`: the text of the failed Command of the Card that Oban runs again or stopped.
  - `stopped_at`: the Check that stops its walk, and its result (conductor#531).
  - `spec`: the syntactic rules that the text of a Card in Build or Review breaks. [] for none.
  - `refused`: the refusal of its AI Coding Tool's guard that its Engineer is stuck on, with the Card's line that
    names it (conductor#512).
  - `blockers`: the open blockers of a Card in Build or Review. [] for none.
  - `unreported`: the required checks with no status on the newest commit of a Card in Build. It holds that commit
    and the time "No CI started after" passes for it. It is `:unknown` when the required checks name an older commit
    than the pull request's head.
  - `irreversible?`: whether the Card has or ever had the label `change/irreversible` (conductor#759), and the Owner has
    not granted its merge (conductor#652).
  - `label_off`: the Card, when it is `irreversible?` and the label went off it (conductor#759).
  - `merge_budget`: the merge budget in seconds from the merges that Gitea holds (`merge_budget/1`). 10 minutes when
    it is missing. `:unknown` before the Measures Sensor reads them (conductor#537).
  - `waiting?`: whether the newest Build queue holds the Card, so it waits its turn for an Engineer. `:unknown`
    before the first Build queue.
  - `place`: the count of the Cards ahead of it in the build queue (conductor#575).
  - `dying?`: whether the newest Build queue names its Engineer as one that keeps dying soon after its start, so
    Conductor starts it no more (conductor#654).
  - `queued`: the count of the Cards ahead of it in the merge queue of its repo (conductor#548). 0 for the head of
    an order (conductor#600).
  - `started`: the time that Conductor queued the start of the Card's Engineer (conductor#533). It is set only when
    that start is the Card's newest completed Command that moves it.
  - `merged?`: whether Conductor merged the pull request. It comes from Conductor's own Commands (conductor#491).
  - `ending?`: whether the `stop_engineer` Command asked the session to end (conductor#491).
  - `acting`: the Command of the Card in flight (conductor#492).
  - `ended_at`: the end of the Card's newest ended Stop (conductor#492).
  - `acted`: the Card's newest done Command that moves it, from the job queue (conductor#496, conductor#545).
  - `unread?`: whether the StateKeeper did not read the Card since its newest write (conductor#600).
  - `question`: the text of the Engineer's open question: the newest comment on the Card, while it is the Engineer's
    question (conductor#650).
  - `owner_step`: the Owner step of each failed job of the red newest commit, one line each, when every failed job
    names one (the `PullRequest` Fact, conductor#674).
  """
  @type view :: %{
          required(:stage) => atom() | nil,
          required(:over) => atom() | nil,
          required(:ci) => String.t() | nil,
          optional(:unlinked) => %{card: String.t(), pull: pos_integer()} | nil,
          optional(:pull) => pos_integer() | nil,
          optional(:pushed_at) => DateTime.t() | nil,
          required(:engineer) => Engineer.t() | nil,
          required(:green_since) => DateTime.t() | nil,
          required(:conductor_error) => String.t() | nil,
          optional(:stopped_at) => {module(), :pass | :fail | :wait | nil} | nil,
          optional(:spec) => [String.t()],
          optional(:refused) => Refusals.named() | nil,
          optional(:blockers) => [blocker()],
          optional(:unreported) => unreported() | :unknown | nil,
          optional(:irreversible?) => boolean(),
          optional(:label_off) => String.t() | nil,
          optional(:merge_budget) => pos_integer() | :unknown,
          optional(:waiting?) => boolean() | :unknown,
          optional(:place) => non_neg_integer() | nil,
          optional(:dying?) => boolean(),
          optional(:queued) => non_neg_integer() | nil,
          optional(:merged?) => boolean(),
          optional(:ending?) => boolean(),
          optional(:started) => DateTime.t() | nil,
          optional(:acting) => acting() | nil,
          optional(:ended_at) => DateTime.t() | nil,
          optional(:acted) => acted() | nil,
          optional(:unread?) => boolean(),
          optional(:question) => String.t() | nil,
          optional(:owner_step) => String.t() | nil
        }

  @typedoc """
  The newest done Command that moves the Card: its name, and the time that Oban completed its job (conductor#496,
  conductor#545).
  """
  @type acted :: %{command: String.t(), at: DateTime.t()}

  @typedoc "A Command of the Card that Oban holds to run or runs, and the time that Conductor queued it (conductor#492)."
  @type acting :: %{command: String.t(), since: DateTime.t()}

  @typedoc """
  One open Card that a Card waits on (`Conductor.Core.Facts.Blockers`): its name and title, its column (nil for none)
  and the time it entered that column (nil for unknown).
  """
  @type blocker :: %{
          required(:card) => String.t(),
          required(:title) => String.t(),
          required(:column) => String.t() | nil,
          required(:since) => String.t() | nil
        }

  @typedoc "The required checks with no status on `commit`, and the time `over` that \"No CI started after\" passes."
  @type unreported :: %{commit: String.t(), checks: [String.t()], over: DateTime.t()}

  @typedoc "The open Stop of a Card: its Cause and its start."
  @type open :: %{
          required(:cause) => String.t(),
          required(:began_at) => DateTime.t(),
          optional(atom()) => term()
        }

  @typedoc """
  What the Owner must see of an open Stop at a Clock Fact: it shows, it became a Delay, or it ended after it showed or
  became a Delay.
  """
  @type notice :: :shown | :delayed | :ended

  @typedoc """
  One change to the Stops of a Card: end the open Stop at a time, by someone or something; start a new one; or give the
  open `conductor-error` Stop the new text of its failed Command (conductor#284).
  """
  @type change :: {:end, DateTime.t(), String.t()} | {:start, map()} | {:text, String.t() | nil}

  @doc """
  The changes to the Stops of the Card of `view` at `now`, with `open` its open Stop or nil: none while the Cause and
  its start stay the same, and none while an unread Fact hides the Cause (conductor#491). A Stop ends at the time that its end is known (a prompt, or the Engineer's next turn end),
  else at `now`, and the next Stop starts at that same time. A new Stop never starts before the end of the Card's newest ended Stop (`ended_at`),
  so no two Stops of a Card overlap. An open `ci-running` Stop that CI can still end stays until CI ends or a newer push
  comes (conductor#747). An open `conductor-error` Stop whose failed Command or error changed gets its new
  text.
  """
  @spec changes(open() | nil, view(), DateTime.t()) :: [change()]
  def changes(nil, view, now) do
    view = seen_push(view, now)
    {cause, since} = view |> cause(now) |> budget_known(nil)
    start(cause, since || now, view)
  end

  def changes(open, view, now) do
    view = seen_push(view, now)
    {cause, since} = view |> left_stop(open, now) |> cause(now) |> budget_known(open)

    # None while an unread Fact hides the Cause, but the end of a refusal's Stop that the Engineer moved past
    # (conductor#512).
    case cause do
      :unknown -> if moved_past?(open, view), do: [{:end, now, "engineer"}], else: []
      cause -> moved(open, {cause, since}, view, now)
    end
  end

  # The view with no push after `now`: the clock of the Git host can be ahead of Conductor's, and no Stop starts or ends
  # after its Clock Fact (conductor#747).
  defp seen_push(view, now),
    do: if(after?(Map.get(view, :pushed_at), now), do: %{view | pushed_at: nil}, else: view)

  # The view with the time at which the Card leaves the state of its open Stop, when that Stop is not Conductor's own
  # `conductor-error` (conductor#649): if the Card now waits on Conductor's next Command, that wait starts at this
  # Clock Fact, the read that first shows it, and not at an older done Command. A `ci-running` Stop stays open over the
  # turns of the Engineer (conductor#747), so the end of CI, and not an older hook, starts the state after it.
  defp left_stop(view, %{cause: "conductor-error"}, _now), do: view

  defp left_stop(view, open, now) do
    view = Map.put(view, :left_stop_at, now)

    if ci_wait?(open) and walk_cause(view) != "ci-running",
      do: Map.put(view, :ci_ended_at, now),
      else: view
  end

  # True for an open Stop that CI can still end: not one past "No CI started after".
  defp ci_wait?(open), do: open.cause == "ci-running" and not stalled?(open)

  # A green Card whose merge budget is unknown (conductor#537): an open `merge-not-run` Stop stays, as its end is
  # unknown. With any other open Stop, or none, the Card is within its budget, so no Stop starts.
  defp budget_known({"merge-not-run", :unknown}, %{cause: "merge-not-run"}), do: {:unknown, nil}
  defp budget_known({"merge-not-run", :unknown}, _open), do: {nil, nil}
  defp budget_known(cause, _open), do: cause

  # The changes when the Cause is known: those of a wait on the CI of one push (conductor#747), else those of the new
  # state.
  defp moved(open, {cause, since} = state, view, now) do
    cond do
      newer_push?(open, cause, view) ->
        [{:end, view.pushed_at, ender(open)} | start(cause, since || view.pushed_at, view)]

      same_ci?(open, state, view) ->
        []

      true ->
        new_state(open, state, view, now)
    end
  end

  # The end at the time that the new state began, the new text of the same Cause, or the end now.
  defp new_state(open, {cause, since}, view, now) do
    cond do
      after?(since, open.began_at) ->
        [{:end, since, ended_by(open, cause, view)} | start(cause, since, view)]

      cause == open.cause ->
        new_text(open, view)

      true ->
        [{:end, now, ended_by(open, cause, view)} | start(cause, now, view)]
    end
  end

  # True when a push after the start of `open`, a wait on CI, ends it (conductor#747). A Card that waits on something
  # else than CI ends the Stop by its own Rule.
  defp newer_push?(open, cause, view),
    do:
      ci_wait?(open) and cause in [nil, "ci-running"] and view.over == nil and
        after?(Map.get(view, :pushed_at), open.began_at)

  # True while `open` still waits on the CI of its push (conductor#747): the walk stops at a Check of CI, and the Card
  # waits on CI, its Engineer works, or a Command runs within the acting budget.
  defp same_ci?(open, {cause, _since} = state, %{over: nil, stage: stage} = view)
       when stage in [:build, :review] and cause in [nil, "ci-running"],
       do: ci_wait?(open) and walk_cause(view) == "ci-running" and not no_ci?(open, state, view)

  defp same_ci?(_open, _state, _view), do: false

  # True when "No CI started after" passed after the start of `open`: a new Stop starts, which names the checks.
  defp no_ci?(open, {"ci-running", since}, %{unreported: %{over: since}}),
    do: after?(since, open.began_at)

  defp no_ci?(_open, _state, _view), do: false

  @doc """
  The notices of `open`, the open Stop of a Card or nil, when `changes` (of `changes/3`) are written at `now`. An end
  gives `:ended` when the Stop showed or became a Delay. A Stop that stays open gives `:delayed` when it passes its
  time budget with no `delayed_at` yet, and `:shown` from 2 minutes on.
  """
  @spec notices(open() | nil, [change()], DateTime.t()) :: [notice()]
  def notices(nil, _changes, _now), do: []

  def notices(open, [{:end, at, _by} | _starts], _now) do
    if shown?(open, at) or Map.get(open, :delayed_at) != nil, do: [:ended], else: []
  end

  def notices(open, [{:text, _text}], now), do: notices(open, [], now)

  def notices(open, [], now) do
    delayed =
      if delayed?(open, now) and Map.get(open, :delayed_at) == nil, do: [:delayed], else: []

    if shown?(open, now), do: [:shown | delayed], else: delayed
  end

  # True when `open` has passed the time budget of its Cause at `now`.
  defp delayed?(open, now) do
    left = time_left(open, now)
    left != nil and left <= 0
  end

  @doc "The seconds left of the time budget of `open` at `now`: below 0 past it, nil for a Cause with no budget."
  @spec time_left(open(), DateTime.t()) :: integer() | nil
  def time_left(%{cause: cause, began_at: began_at}, now) do
    case @budgets[cause] do
      nil -> nil
      budget -> budget - DateTime.diff(now, began_at)
    end
  end

  @doc """
  The merge budget in seconds, from `waits`: the seconds from green CI to merge of the merges of reversible pull
  requests, the newest first. It is the 90th percentile (nearest rank) of the newest 100, and 10 minutes until 20 exist.

      iex> Conductor.Core.Stops.merge_budget(List.duplicate(60, 19))
      600
      iex> Conductor.Core.Stops.merge_budget(List.duplicate(600, 17) ++ [840, 1800, 1800])
      840
  """
  @spec merge_budget([non_neg_integer()]) :: pos_integer()
  def merge_budget(waits) when length(waits) < @min_merges, do: @default_merge_budget

  def merge_budget(waits) do
    newest = waits |> Enum.take(@max_merges) |> Enum.sort()
    rank = ceil(length(newest) * @merge_percentile / 100)
    max(Enum.at(newest, rank - 1), 1)
  end

  @doc """
  The head of the pull request of `entry`, a Card of the StateKeeper, while its walk stops at `RequiredChecksReported`
  (`Known.unreported?/1`, conductor#122, conductor#531): a check that master requires has no status on the head.
  Else nil. `StateKeeper.StopView` times "No CI started after" for this commit from the push time (conductor#533). A
  branch behind master passes that Check, so it is never timed.

  It also gives nil while a job of the commit runs (conductor#527). A job that needs other jobs has no status until
  they end.
  """
  @spec unreported_head(map() | nil) :: binary() | nil
  def unreported_head(%{
        walk: %{check: check},
        facts: %{
          required_checks: %{commit: head},
          pull_request: %{head: head, merged: false, ci: ci}
        }
      })
      when is_binary(head) and ci != "pending",
      do: if(Known.unreported?(check), do: head)

  def unreported_head(_entry), do: nil

  @doc """
  The required checks of `checks`, a `RequiredChecks` Fact, with no status on its commit, and the time `over` that
  "No CI started after" passes for them (conductor#122, conductor#673). `over` is `wait` seconds after the later of
  `pushed_at`, the Git host's time of the newest push (conductor#533), and `ended_at`, the newest end of a required
  check of the commit. So a job that waits its turn after the other jobs end gets its full wait.

  nil while a required check of the commit runs (`running`): a job that needs other jobs, such as `e2e`, has no status
  until they end, so no check of the commit is "No CI started".
  """
  @spec unreported(map(), integer(), non_neg_integer()) :: unreported() | nil
  def unreported(checks, pushed_at, wait) do
    if Map.get(checks, :running, []) == [] do
      from = max(pushed_at, Map.get(checks, :ended_at) || pushed_at)

      %{
        commit: checks.commit,
        checks: checks.required -- checks.reported,
        over: DateTime.add(DateTime.from_unix!(from), wait)
      }
    end
  end

  @doc ~s(The words of `cause` on the Card, such as "waiting on CI" for `ci-running`, or of the state `:background` or `:comment`.)
  @spec words(String.t() | :background | :comment) :: String.t()
  # No Cause: a Card whose idle Engineer waits on its own background job has no Stop (conductor#492).
  def words(:background), do: "waiting on its background job"

  # No Cause: the Engineer acts, so a Card whose merge waits for its answer to a Comment has no Stop (conductor#696).
  def words(:comment), do: "waiting for the Engineer to act on a comment"
  def words(cause), do: Map.fetch!(@words_of, cause)

  @doc "True when a walk that stops at `check` waits for the Engineer's answer to a Comment (`words/1`, conductor#696)."
  @spec comment?(module() | nil) :: boolean()
  defdelegate comment?(check), to: Known

  @typedoc "A state of a status pill: a Cause, or a state of a Card that no Stop holds."
  @type pill_state ::
          String.t()
          | :working
          | :asking
          | :idle
          | :draft
          | :done
          | :deploying
          | :shipped

  @typedoc "The kind of a status pill, which sets its color."
  @type pill_kind :: :moving | :machine | :person | :broke | :not_running

  @doc ~s(The short word and the kind of the status pill of `state`, such as `{"CI", :machine}` for `ci-running`.)
  @spec pill(pill_state()) :: {String.t(), pill_kind()}
  def pill(state), do: Map.fetch!(@pill_of, state)

  @doc """
  Whether `item`, an item of the TechLead's to-do list, needs the TechLead to act (conductor#446, conductor#650): true
  when the TechLead ends its Stop (`ender/1`), also for an item that is no Stop, such as `deploy-failed`, and when a
  machine (CI, the Build queue, Conductor) did not end its Stop within the time budget (`delayed_at`, or no time left).
  An item is quiet while a machine ends it, while the blocker ends it, and while the Owner ends it: the
  Owner hears of it as a Delay. A `ci-running` Stop past "No CI started after" needs action: no CI ends it
  (conductor#516). Only an item that needs action makes Conductor type the TechLead's to-do list.
  """
  @spec needs_action?(%{required(:cause) => String.t(), optional(atom()) => term()}) :: boolean()
  def needs_action?(item) do
    case ender(item) do
      "tech-lead" -> true
      machine when machine in ["ci", "build-queue", "conductor"] -> late?(item)
      _owner_or_blocker -> false
    end
  end

  # True when the Stop of `item` passed its time budget.
  defp late?(item),
    do:
      Map.get(item, :delayed_at) != nil or
        (is_integer(item[:time_left]) and item[:time_left] <= 0)

  @doc """
  The one Actor who ends the Stop of `item` (`Known.ender/2`, conductor#650): the Owner, the TechLead, CI, the Build
  queue, Conductor or the blocker. Its text tells whether the machine of the wait can no longer end it (`stalled?/1`).
  """
  @spec ender(%{required(:cause) => String.t(), optional(atom()) => term()}) :: Known.ender()
  def ender(%{cause: cause} = item), do: Known.ender(cause, stalled?(item))

  # True when the machine of the wait of `item` can no longer end it: its text names the checks that no CI started
  # past "No CI started after" (conductor#516), the login that failed again after Conductor's restart
  # (conductor#564), or a blocker in no column of the Board (conductor#695).
  defp stalled?(%{cause: "ci-running", text: @no_ci_started <> _checks}), do: true
  defp stalled?(%{cause: "logged-out", text: @login_again <> _rest}), do: true

  defp stalled?(%{cause: "blocked", text: text}) when is_binary(text),
    do: String.contains?(text, "\"" <> @no_column <> ".")

  defp stalled?(_item), do: false

  # The words that name the one Actor who ends the Stop of `item` (`ender/1`, conductor#650), such as "the TechLead".
  defp acts(item), do: Map.fetch!(@acts, ender(item))

  @doc """
  The one act of the Owner that ends `open`, the open Stop of the Card of `view` (conductor#782): the first line of the
  Owner's email, and its key. nil for a Stop that the Owner does not end. It comes from what the Card waits on, in the
  order of the Stop's text, and never from the last message of the Engineer, which changes while the Card still waits on
  the same act:

  - an open dialog of the Engineer: the answer to it. The act names the time of the dialog, so each dialog is a new
    question, and one dialog stays one question when its Stop starts again;
  - a red CI whose failed jobs each name an Owner step: the steps;
  - an Irreversible Card with no grant of its merge: the line that approves it;
  - anything else: a read of the Card's last comment.
  """
  @spec act(%{required(:card) => String.t(), optional(atom()) => term()}, view()) ::
          String.t() | nil
  def act(%{card: card} = open, view) do
    if ender(open) == "owner", do: act_of(card, view)
  end

  defp act_of(card, %{engineer: engineer} = view) do
    cond do
      asking?(engineer) ->
        "Answer the dialog that the Engineer opened at #{OwnerTime.format(engineer.at)}: " <>
          (engineer.text || "open its session.")

      is_binary(view[:owner_step]) ->
        view.owner_step

      view[:irreversible?] == true ->
        "Approve the merge: write \"merge #{card}\" in the TechLead's chat."

      true ->
        "Read the last comment of the Card."
    end
  end

  @doc """
  The comment that alerts the Owner of the Delay of `open`: its Cause, its words, its start, and who must act
  (conductor#275), by the one ender of its Stop (`ender/1`, conductor#650). For a `conductor-error` Stop it also
  quotes the text of the Stop, the failed Command and its last error (conductor#284). For a `blocked` Stop it quotes
  the text that names each blocker (conductor#122).
  """
  @spec alert(open()) :: String.t()
  def alert(%{cause: cause, began_at: began_at} = open),
    do:
      "<!-- from=conductor -->\nConductor saved a Delay: this Card is \"#{words(cause)}\" (`#{cause}`) since " <>
        OwnerTime.format(began_at) <>
        ", past the time budget of its Cause. " <>
        who_acts(open) <>
        " The Progress page shows the Delay until the Stop ends." <> quote_text(open)

  defp who_acts(open) do
    case ender(open) do
      "owner" -> "The Owner must act."
      "tech-lead" -> "The TechLead must act, or Conductor has a bug."
      _machine -> upcase_first(acts(open)) <> " did not end it in time: the TechLead must act."
    end
  end

  # `words` with its first letter in upper case, the rest as it is: "the Build queue" gives "The Build queue".
  defp upcase_first(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest

  # The text of a `conductor-error` or a `blocked` Stop, as a block below the comment; nothing for any other Stop.
  defp quote_text(%{cause: cause, text: text})
       when cause in ["conductor-error", "blocked"] and is_binary(text) and text != "",
       do: "\n\n" <> text

  defp quote_text(_open), do: ""

  defp shown?(%{began_at: began_at}, at), do: DateTime.diff(at, began_at) >= @shown_after

  # The Cause of the Card of `view` at `now`, or nil when the Card moves, or `:unknown` when an unread Fact hides it,
  # with the time that the state began when the Card knows it, or nil. The Rules give the Cause, and
  # `Conductor.Core.Stops.Known` reads it against the finished Commands and the unread Facts (conductor#491).
  defp cause(view, now) do
    view =
      view
      |> Map.put(:waits_on, walk_cause(view))
      |> Map.put(:engineer_act, engineer_act(view))
      |> Map.replace(:queued, Known.place(view))

    {cause, since} = rules(view, now)

    case Known.cause(cause, unread(view, cause)) do
      "no-reason" -> next(since, view, now)
      ^cause -> {cause, since}
      known -> {known, nil}
    end
  end

  # The view with `unread?` only when the Cause can come from the Card's Facts (conductor#600): an Engineer on a dialog
  # waits on the Owner by its newest hook itself, which is no old Fact.
  defp unread(view, "owner-decision") do
    if asking?(view.engineer), do: Map.put(view, :unread?, false), else: view
  end

  defp unread(view, _cause), do: view

  # A Card that no Rule names waits on Conductor's next Command (conductor#492): no Stop within the acting budget, and
  # `conductor-error` from the end of the budget. The budget runs from the later of the start of its state and its
  # newest done Command (conductor#496). With neither known, no Stop.
  defp next(since, view, now) do
    over = late(waits_from(since, view), now)
    {Known.named("no-reason", over != nil), over}
  end

  # The time from which a Card waits on Conductor's next Command: the latest of `since`, the time of the Card's newest
  # done Command, and the read that first showed the wait (conductor#649): the end of the Card's newest ended Stop, or
  # this Clock Fact when the Card leaves its open Stop. The `stops` table holds both, so a restart keeps them. nil when
  # none is known.
  defp waits_from(since, view) do
    acted = Map.get(view, :acted)

    [
      since,
      acted && acted.at,
      Map.get(view, :ended_at),
      Map.get(view, :left_stop_at)
    ]
    |> latest()
  end

  # The latest of `times`, nil ones aside; nil when none is known.
  defp latest(times), do: times |> Enum.reject(&is_nil/1) |> Enum.max(DateTime, fn -> nil end)

  defp rules(%{over: over, engineer: %Engineer{}}, _now) when over != nil,
    do: {"session-not-ended", nil}

  defp rules(%{over: over}, _now) when over != nil, do: {nil, nil}

  # A Card in Draft that the Owner moved into Build waits on a blocker or on a broken text, by the Check that stops its
  # walk (conductor#531). At any other Check it waits for the Owner's move: no Stop.
  defp rules(%{stage: :draft, waits_on: cause}, _now) when cause in ["blocked", "spec-invalid"],
    do: {cause, nil}

  defp rules(%{stage: stage}, _now) when stage not in [:build, :review], do: {nil, nil}

  defp rules(%{refused: %{at: at}}, _now) when is_integer(at),
    do: {"guard-refused", DateTime.from_unix!(at)}

  defp rules(%{conductor_error: text}, _now) when is_binary(text), do: {"conductor-error", nil}

  # The Engineer's session lost its Claude login (conductor#564): from the end of the turn that failed.
  defp rules(%{engineer: %Engineer{logged_out: true, at: at}}, _now), do: {"logged-out", at}

  # Conductor acts: a Command of the Card is queued or runs (conductor#492). It takes the place of the Cause that the
  # Rules below give, until the Command's result comes, and gives `conductor-error` past the acting budget. A Card that
  # moves keeps its own state and time, and an open dialog of the Engineer stays the Owner's.
  defp rules(%{acting: %{since: since}, engineer: engineer} = view, now) do
    case rules(%{view | acting: nil}, now) do
      {nil, _since} = moves ->
        moves

      {"owner-decision", _since} = asks ->
        if asking?(engineer), do: asks, else: in_flight(since, now)

      _waits ->
        in_flight(since, now)
    end
  end

  # The newest turn of the Engineer ended on an API error (Rule 6c, conductor#746). A lost login has its own Rule above.
  defp rules(%{stage: :build, engineer: %Engineer{hook: "StopFailure", at: at}}, _now),
    do: {"tech-lead-decision", at}

  # The code review of the newest commit still blocks after the last fix try: the walk stops at CodeReviewPassed with
  # Fail (conductor#165, conductor#531), and the TechLead decides (conductor#650), in Build since the review runs there
  # (conductor#630), whatever the Engineer runs. A Card in Build that the Build queue holds waits its turn for an
  # Engineer first. The merge queue holds only a Card whose walk stops at MasterCurrent (conductor#548), so a stale
  # place in it gives no `merge-waiting` here. An Irreversible Card with no grant of its merge waits the same way, on
  # the Owner (`Reversible` with Wait, conductor#652). A wait that only the Engineer ends (`engineer_act`) follows the
  # state of the Engineer below (Rule 17a, conductor#794).
  defp rules(%{stage: :review, waits_on: cause}, _now) when cause in @decisions,
    do: {cause, nil}

  defp rules(%{stage: :build, waits_on: cause} = view, _now)
       when cause in @decisions and view.engineer_act == nil and
              (not is_map_key(view, :waiting?) or view.waiting? != true),
       do: {cause, nil}

  # Only the Owner merges an irreversible Card: it waits on the Owner from its green CI (conductor#94).
  defp rules(
         %{stage: :review, ci: "success", irreversible?: true, green_since: %DateTime{} = green},
         _now
       ),
       do: {"owner-decision", green}

  # The merge budget counts from the green CI. The job queue holds the merges that Conductor ran, so a restart keeps
  # them (conductor#545). Before the Measures Sensor reads the merges from Gitea, the budget is unknown
  # (conductor#537), so the end of the budget is unknown. `budget_known/2` keeps an open `merge-not-run` Stop and
  # starts none.
  defp rules(
         %{stage: :review, ci: "success", green_since: %DateTime{}, merge_budget: :unknown},
         _now
       ),
       do: {"merge-not-run", :unknown}

  defp rules(%{stage: :review, ci: "success", green_since: %DateTime{} = green} = view, now) do
    over = DateTime.add(green, Map.get(view, :merge_budget, @default_merge_budget))

    if DateTime.compare(now, over) == :lt, do: {nil, nil}, else: {"merge-not-run", over}
  end

  # The Engineer of a Card in Build keeps dying soon after its start, and none runs (Rule 9a, conductor#654): Conductor
  # starts it no more, so the TechLead decides. It comes before Rule 10, as the newest start of such a Card ran.
  defp rules(%{stage: :build, engineer: nil, dying?: true}, _now),
    do: {"engineer-keeps-dying", nil}

  # The Engineer of a Card in Build starts (Rule 10, conductor#472, conductor#533). Its newest completed Command that
  # moves it is the start that Conductor queued at `started`. No Engineers Fact names its session yet, or the session
  # sent no hook. A Card that the Build queue holds waits its turn instead. The budget runs from the start job's
  # insert time, so a restart keeps its end.
  defp rules(%{stage: :build, engineer: engineer, started: %DateTime{} = at} = view, now)
       when (engineer == nil or engineer.hook == nil) and
              (not is_map_key(view, :waiting?) or view.waiting? != true),
       do: starting(at, now)

  defp rules(%{engineer: %Engineer{hook: nil}}, _now), do: {nil, nil}

  defp rules(%{engineer: engineer} = view, now) do
    case EngineerState.state(engineer) do
      :working ->
        {nil, state_since(engineer, view)}

      :asking ->
        {"owner-decision", engineer.at}

      _idle ->
        cause = idle(engineer, view)
        {cause, since(cause, view, now, state_since(engineer, view))}
    end
  end

  # The start of the state of a Card whose Engineer works or is idle: the Engineer's newest hook, or the Clock Fact that
  # shows the end of the CI that the Card waited on (`left_stop/3`, conductor#747). nil for no Engineer.
  defp state_since(_engineer, %{ci_ended_at: at}), do: at
  defp state_since(engineer, _view), do: time(engineer)

  defp asking?(engineer), do: EngineerState.state(engineer) == :asking

  # No Stop within the acting budget from the queue of the Command; past it, `conductor-error` from its end.
  defp in_flight(since, now) do
    case late(since, now) do
      nil -> {nil, nil}
      over -> {"conductor-error", over}
    end
  end

  # The one late timer of Conductor (conductor#536): the end of the acting budget from `from`, once `now` reached it;
  # nil within the budget, or when `from` is unknown. A Command in flight and a Card that waits on Conductor's next
  # Command both read it.
  defp late(nil, _now), do: nil

  defp late(from, now) do
    over = DateTime.add(from, @acting_budget)
    if DateTime.compare(now, over) == :lt, do: nil, else: over
  end

  # No Stop within the start budget; past it, the Engineer did not start, from the end of the budget.
  defp starting(since, now) do
    over = DateTime.add(since, @start_budget)
    if DateTime.compare(now, over) == :lt, do: {nil, nil}, else: {"engineer-not-started", over}
  end

  # A `ci-running` Stop of a check with no status starts again when "No CI started after" passes, so its text names the
  # checks (conductor#122).
  defp since("ci-running", %{unreported: %{over: over}}, now, at) do
    if DateTime.compare(now, over) == :lt, do: at, else: over
  end

  defp since(_cause, _view, _now, at), do: at

  # The Cause of an idle Engineer, or of a Card with no session: what the Card waits on, whatever the Engineer's words.
  # An Engineer that waits on its own background job waits on no person (conductor#492).
  defp idle(engineer, view), do: engineer |> waits(view) |> Known.job(jobs?(engineer))

  defp jobs?(%Engineer{jobs: jobs}) when is_integer(jobs) and jobs > 0, do: true
  defp jobs?(_engineer), do: false

  # An idle Engineer whose question is the newest comment on its Card waits on the TechLead's answer (conductor#650).
  defp waits(%Engineer{}, %{stage: :build, question: question}) when is_binary(question),
    do: "tech-lead-decision"

  # A Card in Build that the Build queue holds waits its turn for an Engineer, whatever its pull request
  # (conductor#359).
  defp waits(nil, %{stage: :build, waiting?: true}), do: "engineer-waiting"
  defp waits(_engineer, %{stage: :build, unlinked: %{}}), do: "pull-request-unlinked"

  # A green branch behind master waits its turn in the merge queue of its repo (conductor#548). `cause/2` keeps the
  # place only of a Card whose walk stops at MasterCurrent (`Known.place/1`, conductor#630).
  defp waits(_engineer, %{stage: :build, queued: ahead}) when is_integer(ahead) and ahead > 0,
    do: "merge-waiting"

  # An idle Engineer of a Card in Build with no pull request and no CI waits for a person, and the TechLead reads it
  # first (conductor#121, conductor#650).
  defp waits(%Engineer{}, %{stage: :build, ci: nil, pull: nil}), do: "tech-lead-decision"

  # A red CI whose failed jobs each name an Owner step waits on the Owner, not on the Engineer (conductor#674).
  defp waits(_engineer, %{waits_on: "ci-failed", owner_step: step}) when is_binary(step),
    do: "owner-decision"

  # Only an Engineer ends this wait, and none runs: the Card waits on Conductor, which starts one (conductor#794).
  defp waits(nil, %{engineer_act: act}) when act != nil, do: "no-reason"

  # Each other Card waits on what the Check that stops its walk names (conductor#531): CI while a required check has no
  # status or CI runs, such as after `update_branch` (conductor#496), a red CI, or Conductor's next Command.
  defp waits(_engineer, view), do: view.waits_on

  # The Cause of the Check that stops the Card's walk, with its result (`Known.waits_on/2`, conductor#531).
  defp walk_cause(%{stopped_at: {check, result}}), do: Known.waits_on(check, result)
  defp walk_cause(_view), do: Known.waits_on(nil, nil)

  # The act of the Engineer that alone ends the wait of the Card's walk (`Known.engineer_act/2`, conductor#794), or nil.
  defp engineer_act(%{stopped_at: {check, result}}), do: Known.engineer_act(check, result)
  defp engineer_act(_view), do: nil

  defp start(nil, _at, _view), do: []
  defp start(:unknown, _at, _view), do: []

  defp start(cause, at, view) when cause in @causes do
    at = at |> later(Map.get(view, :ended_at)) |> later(pushed(cause, view))
    [{:start, %{cause: cause, began_at: at, text: text(cause, view, at)}}]
  end

  # A wait on CI starts at the newest push or after it, such as the push of an `update_branch` after the Engineer's turn
  # (conductor#747): so an older push never ends it.
  defp pushed("ci-running", view), do: Map.get(view, :pushed_at)
  defp pushed(_cause, _view), do: nil

  # The later of two times; `at` when `floor` is nil.
  defp later(at, nil), do: at
  defp later(at, floor), do: if(DateTime.compare(at, floor) == :lt, do: floor, else: at)

  # The text of a Stop that starts at `at`: each open blocker, each rule that the Card's text breaks, the refusal of the
  # guard and the Card's line, the form that links an unlinked pull request, each required check with no status once
  # "No CI started after" passed, else the Engineer's last message.
  defp text("blocked", %{blockers: blockers}, at),
    do: blockers |> Enum.map_join(" ", &blocker_line(&1, at)) |> String.slice(0, @text_length)

  defp text("ci-running", %{unreported: %{over: over, commit: commit, checks: checks}} = view, at) do
    if DateTime.compare(at, over) == :lt,
      do: text("ci-running", view),
      else:
        String.slice(
          @no_ci_started <>
            "#{commit} in time: these required checks have no status: " <>
            Enum.join(checks, ", ") <> ".",
          0,
          @text_length
        )
  end

  defp text(cause, view, _at), do: text(cause, view)

  # One open blocker: its name and title, its column and its days there, and who it waits on.
  defp blocker_line(%{card: card, title: title, column: column, since: since}, at) do
    "Waits on #{card} \"#{title}\"" <> place(column, since, at) <> waits_on(column) <> "."
  end

  defp place(nil, _since, _at), do: @no_column

  defp place(column, since, at) do
    case since && DateTime.from_iso8601(since) do
      {:ok, entered, _offset} -> ", in #{column} for #{days(DateTime.diff(at, entered, :day))}"
      _unknown -> ", in #{column}"
    end
  end

  defp days(1), do: "1 day"
  defp days(n), do: "#{max(n, 0)} days"

  defp waits_on("Draft"), do: ": it waits on the Owner"
  defp waits_on(_column), do: ""

  defp text("spec-invalid", %{spec: spec}),
    do:
      String.slice(
        "The Card's text breaks these rules: " <> Enum.join(spec, "; ") <> ".",
        0,
        @text_length
      )

  defp text("guard-refused", %{refused: refused}),
    do: refused |> Refusals.text() |> String.slice(0, @text_length)

  defp text("conductor-error", %{conductor_error: text}) when is_binary(text),
    do: String.slice(text, 0, @text_length)

  defp text("conductor-error", %{acting: %{command: command, since: since}}),
    do:
      "Conductor runs the Command `#{command}` since #{OwnerTime.format(since)}, past its time budget of " <>
        "#{div(@acting_budget, 60)} minutes: the Command hangs, or Conductor has a bug."

  defp text("conductor-error", view),
    do:
      "This Card waits on Conductor's next Command, and Conductor ran none for " <>
        "#{div(@acting_budget, 60)} minutes" <> last_command(view) <> " Conductor has a bug."

  defp text("logged-out", view),
    do:
      String.slice(
        logged_out(Map.get(view, :acted)) <> said(view.engineer),
        0,
        @text_length
      )

  defp text("merge-waiting", %{queued: ahead}), do: "#{ahead} ahead in the queue"

  # The place of a Card in the build queue (conductor#575): the head of the queue gets the next free Engineer.
  defp text("engineer-waiting", %{place: 0}), do: "next"

  defp text("engineer-waiting", %{place: ahead}) when is_integer(ahead),
    do: "#{ahead} ahead in the build queue"

  defp text("pull-request-unlinked", %{unlinked: %{card: card, pull: pull}}) do
    [_repo, number] = String.split(card, "#", parts: 2)

    "Gitea does not link pull request ##{pull} to #{card}, so its merge would not close the Card. " <>
      "Write `Closes ##{number}` on the first line of its body."
  end

  # The Owner step of a red CI names what the Owner runs (conductor#674). An open dialog of the Engineer keeps its own
  # text.
  defp text("owner-decision", %{owner_step: step} = view) when is_binary(step) do
    if asking?(view.engineer), do: text(nil, view), else: String.slice(step, 0, @text_length)
  end

  # The Irreversible label went off a Card that waits on the Owner's grant of its merge (conductor#759): the text says
  # so, and names the line that ends the wait. An open dialog of the Engineer keeps its own text.
  defp text("owner-decision", %{label_off: card} = view) when is_binary(card) do
    if asking?(view.engineer),
      do: text(nil, view),
      else:
        "The Irreversible label went off this Card. Conductor still merges it only on the Owner's line " <>
          "\"merge #{card}\"."
  end

  # An Engineer's open question (conductor#650): the TechLead's to-do list quotes it, unless the Engineer's turn ended
  # on an API error, which its own text names (conductor#746).
  defp text("tech-lead-decision", %{question: question, engineer: engineer} = view)
       when is_binary(question) do
    if EngineerState.api_error?(engineer),
      do: text(nil, view),
      else: String.slice(question, 0, @text_length)
  end

  # A wait that only the idle Engineer ends (Rule 17a, conductor#794): the text names the pull request and the act,
  # unless the Engineer's turn ended on an API error.
  defp text("tech-lead-decision", %{engineer: %Engineer{} = engineer} = view) do
    act = engineer_act(view)

    if act == nil or EngineerState.api_error?(engineer),
      do: text(nil, view),
      else: String.slice(paused(act, view) <> said(engineer), 0, @text_length)
  end

  defp text(_cause, %{engineer: engineer}),
    do: engineer && engineer.text && String.slice(engineer.text, 0, @text_length)

  # What the pull request of an idle Engineer waits on (conductor#794).
  defp paused(:end_draft, view),
    do:
      "Pull request ##{view[:pull]} is still a draft, and its Engineer is idle. Only the Engineer removes `WIP:` from " <>
        "its title: the TechLead tells it to go on."

  defp paused(:remove_shortcut, view),
    do:
      "Pull request ##{view[:pull]} still has a shortcut tag that the Card fixes, and its Engineer is idle. Only the " <>
        "Engineer removes the tag: the TechLead tells it to go on."

  # What a `logged-out` Stop waits on (conductor#564): Conductor's one restart, or the TechLead once that restart ran.
  defp logged_out(%{command: "restart_engineer"}),
    do:
      @login_again <>
        ": Conductor's own Claude login is out of date. The TechLead asks the Owner to log Conductor's user in again."

  defp logged_out(_acted),
    do:
      "The Engineer's session lost its Claude login: Conductor writes the login again and restarts the Engineer once."

  defp said(%Engineer{text: text}) when is_binary(text), do: " The session said: " <> text
  defp said(_engineer), do: ""

  # The newest done Command of the Card and its time (conductor#496).
  defp last_command(%{acted: %{command: command, at: at}}),
    do: ": its newest Command is `#{command}` at #{OwnerTime.format(at)}."

  defp last_command(_view), do: "."

  # The new text of an open `conductor-error` Stop whose failed Command or error changed, of an open `merge-waiting`
  # Stop whose place changed (conductor#548), of an open `engineer-waiting` Stop whose place in the build queue
  # changed (conductor#575), and of an open `owner-decision` Stop whose Card lost its Irreversible label
  # (conductor#759); no change for any other Stop.
  defp new_text(%{cause: cause} = open, view)
       when cause in ["conductor-error", "merge-waiting", "engineer-waiting"],
       do: changed_text(open, text(cause, view))

  defp new_text(%{cause: "owner-decision" = cause} = open, %{label_off: card} = view)
       when is_binary(card),
       do: changed_text(open, text(cause, view))

  defp new_text(_open, _view), do: []

  defp changed_text(open, text),
    do: if(text == Map.get(open, :text), do: [], else: [{:text, text}])

  # Who or what ended `open`: the Engineer, which moved past the refusal of a `guard-refused` Stop (conductor#512); the
  # sender of the prompt that started a turn; the Owner, who answered the dialog of an
  # asking Stop, after which a tool ran; the close of the Card or the end of its session; CI, the Build queue or
  # Conductor, which ends the Stop's Cause (`Known.ender/2`, conductor#536); the Engineer, which worked by itself and
  # stopped again; or another Fact of the Card.
  defp ended_by(open, cause, view) do
    cond do
      moved_past?(open, view) -> "engineer"
      # A prompt does not end a wait on CI (conductor#747).
      ci_wait?(open) and view.over == nil -> ender(open)
      true -> ended_by_fact(open, cause, view)
    end
  end

  defp ended_by_fact(_open, nil, %{engineer: %Engineer{hook: "UserPromptSubmit", from: from}}),
    do: from

  defp ended_by_fact(%{cause: "owner-decision"}, nil, %{engineer: %Engineer{hook: "PostToolUse"}}),
       do: "owner"

  defp ended_by_fact(open, _cause, %{over: over}) when over != nil, do: closed_by(open)

  defp ended_by_fact(open, cause, %{engineer: engineer}) do
    case ender(open) do
      machine when machine in ["ci", "build-queue", "conductor"] -> machine
      _person -> ended_by_engineer(open, cause, engineer)
    end
  end

  # The Engineer, which worked by itself and stopped again, or another Fact of the Card.
  defp ended_by_engineer(_open, nil, %Engineer{hook: "PostToolUse"}), do: "engineer"

  defp ended_by_engineer(open, cause, engineer) do
    if cause != nil and after?(time(engineer), open.began_at),
      do: "engineer",
      else: "card-changed"
  end

  # True when `open` is the Stop of a refusal, and the Card's Engineer is stuck on no refusal: a later hook moved it
  # past the refusal (conductor#512).
  defp moved_past?(%{cause: "guard-refused"}, %{engineer: %Engineer{refused: nil}}), do: true
  defp moved_past?(_open, _view), do: false

  defp closed_by(%{cause: "session-not-ended"}), do: "session-ended"
  defp closed_by(_open), do: "card-closed"

  defp time(%Engineer{at: at}), do: at
  defp time(nil), do: nil

  defp after?(%DateTime{} = time, began_at), do: DateTime.compare(time, began_at) == :gt
  defp after?(nil, _began_at), do: false
end
