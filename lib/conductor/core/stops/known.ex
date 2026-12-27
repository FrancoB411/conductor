defmodule Conductor.Core.Stops.Known do
  @moduledoc """
  The last step of the Rules of `Conductor.Core.Stops` (conductor#491): it reads the Cause that the Rules give against
  what the StateKeeper knows of the Card's Facts, so no Stop says a false thing.

  - **A finished Command is a Fact.** When Conductor merged the Card's pull request (`merged?`), a Card in Review waits
    on nothing: the GitHost Sensor did not read the merge yet. So no `merge-not-run`, `owner-decision` or `no-reason`
    starts. A Card whose work is over gets `session-not-ended` only once the `stop_engineer` Command that asks its
    session to end is done (`ending?`): before that, Conductor still ends the session.
  - **An unread Fact is unknown.** When the StateKeeper did not read a Fact yet, the Fact is `:unknown`: the Build
    queue before the first one after a start (`waiting?`), or the required checks of an older commit than the pull
    request's head (`unreported`). A Card with an unknown Fact never gets `no-reason`, which says that the Card waits on
    nothing known: the Cause is `:unknown`, and `Conductor.Core.Stops.changes/3` keeps the open Stop and starts none.
    A Card that the StateKeeper holds no Facts of (`over: :not_open`), such as after a start of Conductor, is unknown
    as a whole: its open Stop keeps its id until the Board Sensor reads the Card from Gitea (conductor#542). So a
    restart sends no Delay again. A green Card behind master (its walk stops at `MasterCurrent`) that the newest merge
    queue does not hold (`queued: nil`) has an unknown place, so it gets no `no-reason` either (conductor#600).
  - **A Fact read before the Card's newest write is unknown** (conductor#600). The Card is `unread?` while the
    StateKeeper did not read it since the Engineer's newest hook or the Card's newest done Command. Then each Cause
    that the Card's Facts give is `:unknown`: the red CI of the old commit, the old code review, the old pull request.
    This rule comes before the merge rule above, so a merged Card keeps its open Stop until the next read. So a push,
    a Command or a merge gives no false Stop. The next read, about 10 seconds later, gives the true one.

  - **An Engineer's own background job is no person's decision** (`job/2`, conductor#492). An idle Engineer whose
    background job still runs waits on that job: its Card gets no `owner-decision` and no `no-reason` Stop.
  - **No Card state falls to `no-reason`** (`named/2`, conductor#492). A Card that no Rule names waits on Conductor's
    next Command: it has no Stop within the acting budget, and `conductor-error` past it.
  - **No Card is stopped by a refusal that the Engineer moved past** (`stuck/2`, conductor#512). The Engineer is stuck
    on a refusal of the AI Coding Tool's guard only while the refusal is its newest hook, or while it waits after the
    end of the turn right after the refusal. Each other hook moves past it, and `Conductor.Core.Stops` gives the Cause
    `guard-refused` only to an Engineer that is stuck.

  - **Each Stop names the one Actor who ends it** (`ender/2`, conductor#516, conductor#650). The words of the Stop,
    the to-do lists and the Owner's email read only it. The Owner ends a Stop of the Owner's own act; CI, the Build
    queue, Conductor and the blocker end a wait while it can still end by itself; and the TechLead ends
    each other Stop. So a `ci-running` Stop past "No CI started after" waits on the TechLead, not on CI.

  - **A Stop's Cause matches the Check that stops the walk** (`waits_on/2`, conductor#531). The walk already names the
    Check that stops the Card (`Conductor.Core.Lifecycle.walk/3`), so the Rules read why a Card waits on CI, on a red
    CI, on a spent code review, on a blocker or on a broken Card text from that Check, and never from the raw Facts
    again. So a branch behind master, which passes `RequiredChecksReported`, never waits on a CI job that master added.

  - **A wait that no Command ends is no error of Conductor** (`Conductor.Core.Stops.EngineerActs`, conductor#794). Only
    the Engineer ends a draft pull request or removes a shortcut tag, so an idle Engineer's Card waits on the TechLead,
    who tells it to go on.

  The functions are pure and small, so Lynx translates them, and Lean proves its laws for every input
  (`test/laws/support/stops_laws.ex`).
  """

  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Core.Stops.EngineerActs

  @typedoc """
  The fields of a Stop view (`t:Conductor.Core.Stops.view/0`) that this step reads: the Stage, whether Conductor merged
  the pull request, whether the `stop_engineer` Command is done, whether the Build queue holds the Card, the
  required checks with no status, the Check that stops the walk, the place of the Card in the merge queue, whether
  the StateKeeper read the Card since its newest write, and why the Card's work is over (`:not_open` for a Card with
  no Facts).
  """
  @type view :: %{
          optional(:stage) => atom() | nil,
          optional(:over) => atom() | nil,
          optional(:merged?) => boolean(),
          optional(:ending?) => boolean(),
          optional(:waiting?) => boolean() | :unknown,
          optional(:unreported) => map() | :unknown | nil,
          optional(:queued) => non_neg_integer() | nil,
          optional(:stopped_at) => {module(), atom() | nil} | nil,
          optional(:unread?) => boolean(),
          optional(atom()) => term()
        }

  # The Causes that the Card's Facts give: a read of the Card can change each of them (conductor#600).
  @of_facts [
    "ci-running",
    "ci-failed",
    "merge-not-run",
    "owner-decision",
    "tech-lead-decision",
    "pull-request-unlinked",
    "no-reason"
  ]

  @doc """
  The Cause that a Stop of the Card of `view` starts with, from `cause`, the Cause of the Rules: nil for no Stop, and
  `:unknown` when an unread Fact hides what the Card waits on, such as each Cause of the Card's Facts while the Card is
  `unread?` (conductor#600).
  """
  @spec cause(String.t() | nil | :unknown, view()) :: String.t() | nil | :unknown
  def cause(_cause, %{over: :not_open}), do: :unknown
  def cause("session-not-ended", %{ending?: true}), do: "session-not-ended"
  def cause("session-not-ended", _view), do: nil

  def cause(cause, %{unread?: true}) when cause in @of_facts, do: :unknown

  def cause(cause, %{stage: :review, merged?: true})
      when cause in ["merge-not-run", "owner-decision", "tech-lead-decision", "no-reason"],
      do: nil

  def cause("no-reason", %{waiting?: :unknown}), do: :unknown
  def cause("no-reason", %{unreported: :unknown}), do: :unknown
  def cause("no-reason", %{stopped_at: {MasterCurrent, _result}, queued: nil}), do: :unknown
  def cause(cause, _view), do: cause

  @doc """
  The place of the Card of `view` in the merge queue of its repo (`queued`, conductor#548), or nil. Only a Card whose
  walk stops at MasterCurrent has a place: the merge queue holds no other Card (`BuildQueue.merging/3`). So a stale
  place of a Card whose walk stops before MasterCurrent, such as at its code review, names no turn (conductor#630).
  """
  @spec place(view()) :: non_neg_integer() | nil
  def place(%{stopped_at: {MasterCurrent, _result}, queued: ahead}), do: ahead
  def place(_view), do: nil

  @doc """
  The Cause of a Card whose walk stops at `check` with `result` (conductor#531): `ci-running` while a required check
  has no status (`RequiredChecksReported`) or CI runs (`CIEnded`), `ci-failed` for a red CI (`CIGreen`),
  `tech-lead-decision` for a code review that still blocks after its last fix try (`CodeReviewPassed` with Fail,
  conductor#650), `owner-decision` for an Irreversible Card that waits on the Owner's grant of its merge (`Reversible`
  with Wait, conductor#652), `blocked` for an open blocker (`NoBlockers`), and `spec-invalid` for a broken Card text
  (`SpecValid`). A Check that only the Engineer ends (`Conductor.Core.Stops.EngineerActs`, conductor#794) gives
  `tech-lead-decision`: a draft pull request (`NotDraft`), and a shortcut tag that stays (`NoShortcuts` with Fail). Each
  other Check, and a walk that no Check stops (nil), gives `no-reason`: the other Rules name what the Card waits on, or
  Conductor itself ends the wait.
  """
  @spec waits_on(module() | nil, :pass | :fail | :wait | nil) :: String.t()
  def waits_on(RequiredChecksReported, _result), do: "ci-running"
  def waits_on(CIEnded, _result), do: "ci-running"
  def waits_on(CIGreen, _result), do: "ci-failed"
  def waits_on(CodeReviewPassed, :fail), do: "tech-lead-decision"
  def waits_on(Reversible, :wait), do: "owner-decision"
  def waits_on(NoBlockers, _result), do: "blocked"
  def waits_on(SpecValid, _result), do: "spec-invalid"
  def waits_on(check, result), do: no_command(EngineerActs.act(check, result))

  # The Cause of a Check that no clause above names, by the act of the Engineer that alone ends its wait.
  defp no_command(nil), do: "no-reason"
  defp no_command(_act), do: "tech-lead-decision"

  @doc "The act of the Engineer that alone ends a walk that stops at `check` with `result` (`EngineerActs.act/2`), or nil."
  @spec engineer_act(module() | nil, :pass | :fail | :wait | nil) ::
          :end_draft | :remove_shortcut | nil
  defdelegate engineer_act(check, result), to: EngineerActs, as: :act

  @doc "True when a walk that stops at `check` waits for the Engineer's answer to a Comment (`EngineerActs.comment?/1`)."
  @spec comment?(module() | nil) :: boolean()
  defdelegate comment?(check), to: EngineerActs

  @doc """
  True when a walk that stops at `check` waits on a required check with no status (`RequiredChecksReported`,
  conductor#531): only then does "No CI started after" time the Card's newest commit. A branch behind master passes
  that Check, so it is never timed.
  """
  @spec unreported?(module() | nil) :: boolean()
  def unreported?(RequiredChecksReported), do: true
  def unreported?(_check), do: false

  @doc """
  The Cause of an idle Engineer's Card from `cause`, the Cause of the Rules, when `jobs?` tells whether a background
  job of the Engineer still runs: nil in place of a person's decision (`owner-decision`, `tech-lead-decision`) and
  of `no-reason` while it runs (conductor#492).
  """
  @spec job(String.t() | nil, boolean()) :: String.t() | nil
  def job("owner-decision", true), do: nil
  def job("tech-lead-decision", true), do: nil
  def job("no-reason", true), do: nil
  def job(cause, _jobs?), do: cause

  @doc """
  The Cause of a Card from `cause` once the unread Facts are read (`cause/2`), when `over?` tells whether the acting
  budget passed: a `no-reason` Card waits on Conductor's next Command, so it has no Stop within the budget, and
  `conductor-error` past it (conductor#492). Each other Cause stays.
  """
  @spec named(String.t() | nil | :unknown, boolean()) :: String.t() | nil | :unknown
  def named("no-reason", false), do: nil
  def named("no-reason", _over?), do: "conductor-error"
  def named(cause, _over?), do: cause

  @typedoc """
  The one Actor who ends a Stop (conductor#516, conductor#650): the Owner (`owner`), whose own act ends it; the
  TechLead (`tech-lead`), whose to-do list holds it, and who ends it or asks the Owner; or a machine that ends the
  wait by itself: CI (`ci`), which reports on the newest commit; the Build queue (`build-queue`), which releases the
  Card when an Engineer ends; Conductor (`conductor`), which restarts an Engineer that lost its login once
  (conductor#564); or the blocker (`blocker`), the Card that a `blocked` Card waits on, whose own Stop names who acts.
  """
  @type ender :: String.t()

  @doc """
  The one Actor who ends a Stop of `cause` (conductor#516, conductor#650), when `stalled?` tells whether the machine
  that ends its wait can no longer end it: nil for no Stop.

  - The Owner ends `owner-decision` (the Owner's own approval, such as the merge of an Irreversible Card or a
    permission dialog) and `not-acknowledged` (an item that the TechLead did not see).
  - CI ends `ci-running` while CI may still start; past "No CI started after" (`stalled?`) the TechLead must act.
  - The Build queue ends `engineer-waiting`, as the Engineer limit bounds that wait, and `merge-waiting`, as each merge
    or failed turn of the repo moves the merge queue on (conductor#548).
  - Conductor ends `logged-out` by one restart of the Engineer; past that restart (`stalled?`) the TechLead must act
    (conductor#564).
  - The blocker ends a `blocked` Stop, also a blocker in Draft that waits on the Owner's move: only the blocker moves.
    A blocker in no column of the Board (`stalled?`) cannot move, so the TechLead must act (conductor#695).
  - The TechLead ends each other Stop, such as `tech-lead-decision`, an Engineer's question, and `guard-refused`: the
    TechLead tells the Engineer another way on the Card, or asks the Owner for the grant.
  """
  @spec ender(String.t() | nil, boolean()) :: ender() | nil
  def ender(nil, _stalled?), do: nil
  def ender("owner-decision", _stalled?), do: "owner"
  def ender("not-acknowledged", _stalled?), do: "owner"
  def ender("blocked", false), do: "blocker"
  def ender("ci-running", false), do: "ci"
  def ender("engineer-waiting", _stalled?), do: "build-queue"
  def ender("logged-out", false), do: "conductor"
  def ender("merge-waiting", _stalled?), do: "build-queue"
  def ender(_cause, _stalled?), do: "tech-lead"

  @typedoc """
  How the Engineer is stuck on a refusal of the AI Coding Tool's guard (conductor#512): the refusal is its newest hook
  (`:newest`), or it ended its turn right after the refusal and waits since (`:turn_ended`); nil when it is not stuck.
  """
  @type stuck :: :newest | :turn_ended | nil

  @typedoc """
  The kind of a hook of the Engineer's session, for `stuck/2`: a refusal of the guard (`PermissionDenied`), the end of
  a turn (`Stop`), the idle notice of Claude Code between turns (a `Notification` of the type `idle_prompt`), or any
  other hook.
  """
  @type hook_kind :: :refusal | :turn_end | :idle_notice | :other

  @doc """
  How the Engineer is stuck on a refusal after a hook of the kind `kind`, when `stuck` is how it was stuck before
  (conductor#512). A refusal makes it stuck. The end of its turn right after the refusal keeps it stuck, and so does
  each idle notice after that end: the Engineer waits on a person. Each other hook moves past the refusal: the
  Engineer works on, so no Stop of the refusal holds the Card.
  """
  @spec stuck(stuck(), hook_kind()) :: stuck()
  def stuck(_stuck, :refusal), do: :newest
  def stuck(:newest, :turn_end), do: :turn_ended
  def stuck(:turn_ended, :idle_notice), do: :turn_ended
  def stuck(_stuck, _kind), do: nil
end
