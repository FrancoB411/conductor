defmodule Conductor.Laws.StopsTest do
  @moduledoc """
  The laws of the Stops (conductor#491, conductor#492, conductor#512, conductor#516, conductor#542, conductor#575,
  conductor#649, conductor#673, conductor#747), as
  properties over Card states and Command results:

  - Each Stop names the one Actor who ends it (conductor#650): for each Cause, the words of the Cause, the two to-do
    lists, the TechLead's need to act, the comment of a Delay and the Owner's email follow `Known.ender/2` alone.
  - A spent code review waits on the TechLead in Build and in Review, and never names a place in the merge queue
    (conductor#165, conductor#630, conductor#650): the merge queue holds only a Card whose walk stops at MasterCurrent.
  - A Card that waits for an Engineer has a Stop that names its place in the build queue, and no Delay
    (conductor#575): its place is its place in the list from which `CommandPicker.admit/1` starts the Engineers.
  - No Stop contradicts a finished Command: a pull request that Conductor merged starts no `merge-not-run`,
    `owner-decision` or `no-reason` Stop in Review, and a session that no `stop_engineer` asked to end yet starts no
    `session-not-ended` Stop.
  - An unread Fact never gives a Stop that says "nothing to wait on": an unknown Build queue, or required checks of an
    older commit than the pull request's head, start no `no-reason` Stop. An unknown merge budget, before the Measures
    Sensor reads Gitea after a start, starts no `merge-not-run` Stop (conductor#537).
  - An unread Card keeps its open Stop (conductor#542): a Card that the StateKeeper holds no Facts of keeps each open
    Stop, and the read of its Facts that gave that Stop keeps its id. An idle Engineer's Card whose pull request no read
    since the Engineer's newest hook names starts no `owner-decision` Stop; an Engineer on a dialog still does.
  - A restart changes no stopped state and sends no alert again (conductor#649): after a start, a partial read of a
    Card, with no column yet and any part of the GitHost Sensor's Facts, ends and starts no Stop that the whole read
    would not end or start. A Card that leaves an open Stop and waits on Conductor's next Command gets
    `conductor-error` only one acting budget after the Clock Fact that first shows the wait.
  - An unread Card starts no Stop from its Facts (conductor#600): while the StateKeeper did not read the Card since the
    Engineer's newest hook or the Card's newest done Command, no Stop of a Cause of the Card's Facts starts.
  - No Card state falls to `no-reason` (conductor#492): whatever the Card state, the Commands in flight, the
    Engineer's hook and background jobs, and the time, each Stop that starts has a named Cause.
  - A restart gives the same Stops (conductor#545): the same Facts and the same done jobs of the Commands give each Card
    the same changes of its Stops, after a warm start that took the runs of the Commands, and after an empty start.
    The StopRecorder keeps no result of a Command; the job queue holds each one.
  - Each stopped state is true now and names someone who can end it (conductor#516): a `ci-running` Stop past "No CI
    started after" needs the TechLead, and a Command still running in Review starts no Stop of a merge or of
    Conductor. A `logged-out` Stop names Conductor until its one restart of the Engineer, and the TechLead after it
    (conductor#564).
  - "No CI started" means CI stopped (conductor#673): a `ci-running` Stop says "No CI started" only when no required
    check of the commit runs, and the wait passed after the later of the push and the newest end of a required check.
  - The Rules give each new state its waiter (conductor#794): each Check of BuildToReview and ReviewToDone that gives
    `no-reason` names what Conductor runs to end that wait, so `conductor-error` is always an error of Conductor.
  - No two Stops of one Card overlap (conductor#492): over a run of Clock Facts, each Stop starts at or after the end
    of the Stop before it, and ends at or after its own start.
  - A Stop holds no engineer and no last_hook (conductor#528): each Stop that starts holds only its Cause, its start and
    its text, since no code reads the other two columns.
  - A red CI whose failed jobs each name an Owner step waits on the Owner (conductor#674): its Stop is
    `owner-decision`, whose text names each step and which the Owner ends; each other red CI is `ci-failed`.
  - No Card is stopped by a refusal that the Engineer moved past (conductor#512): over a run of hooks of the Engineer's
    session through `Conductor.Core.EngineerState`, a Card whose Engineer sent a later hook after a refusal starts no
    `guard-refused` Stop and keeps none open; a Card whose Engineer is stuck on it is stopped with `guard-refused`.
  - Conductor is late from the end of one acting budget (conductor#536): a `conductor-error` Stop of a Command in
    flight, or of a Card that waits on Conductor's next Command, starts at the end of the acting budget from the start
    of that wait.
  - A Stop that no person ends names the ender of its Cause (conductor#536): a Stop whose Cause CI, the Build queue or
    Conductor ends (`Known.ender/2`) ends by that ender, when no prompt, no dialog answer and no close of the Card ends
    it.

  - A ci-running Stop stays open until CI ends or a newer push comes (conductor#747): a turn of the Engineer or a
    Command within the acting budget changes no open `ci-running` Stop, and each push ends one Stop at most.

  The laws draw each Cause from the budget keys in config, the one list of Causes (conductor#536).

  The property runs the whole path of a Clock Fact: the done jobs of the Commands, as `StateKeeper.StopTable.done/0`
  reads them from the job queue, go through `StateKeeper.StopView.of_jobs/1` (conductor#545), the time of the newest
  `Engineers` Fact through `StateKeeper.StopRecorder.times/2`, the view through `StateKeeper.StopView.of/2`, and the
  changes through
  `Conductor.Core.Stops.changes/3`, with each open Stop or none. The Lean laws of the same names
  (`test/laws/support/stops_laws.ex`) prove the last step of the Rules, `Conductor.Core.Stops.Known.cause/2`, for every
  input. The tests of broken copies carry the tag `law_mutants` (conductor#613). The laws job runs them with
  `MIX_ENV=laws mix test --only law_mutants`. The default `mix test` runs the property.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Approval
  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Core.CommandNames
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.EngineerState
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.Core.Lifecycle.Checks.CommitMatches
  alias Conductor.Core.Lifecycle.Checks.EpicTestMatchesFeature
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.NoConflicts
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.NotDraft
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.PullRequestOpen
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.Checks.Shipped
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone
  alias Conductor.Core.Stops
  alias Conductor.Core.Stops.Known
  alias Conductor.Core.ToDo
  alias Conductor.LawCases
  alias Conductor.Laws
  alias Conductor.Runtime.StateKeeper.StopRecorder
  alias Conductor.Runtime.StateKeeper.StopView
  alias Conductor.Runtime.StateKeeper.ToDoRecorder

  @card "conductor#491"
  @now ~U[2026-12-16 17:06:52Z]

  # The Facts of a Card that the GitHost Sensor sends in one read (conductor#649): a partial read lacks any of them.
  @read_facts [:card, :spec, :approved, :pull_request, :code_review, :required_checks]
  @green ~U[2026-12-16 16:56:51Z]

  # The Causes that the Card's Facts give (conductor#600), as the law AnUnreadCardStartsNoStopFromItsFacts states them.
  # The law names its own list: a law that read `Known`'s list would prove that list against itself.
  @of_facts [
    "ci-running",
    "ci-failed",
    "merge-not-run",
    "owner-decision",
    "pull-request-unlinked",
    "no-reason"
  ]

  # The Causes: the budget keys in config, the one list of Causes (conductor#536).
  @causes Map.keys(Application.compile_env!(:conductor, [Stops, :budgets]))

  # The texts of a Stop for the law of its ender (conductor#650): none, a wait that can still end, and each text that
  # says the machine of its wait can no longer end it.
  @stop_texts [
    nil,
    "Pushed. CI runs.",
    "No CI started on commit c0ffee1 in time: these required checks have no status: test.",
    "The Engineer's Claude login failed again after Conductor restarted the Engineer: the login is out of date.",
    "Waits on conductor#9 \"A blocker\", in Review for 1 day.",
    "Waits on conductor#9 \"A blocker\", in Draft for 2 days: it waits on the Owner.",
    "Waits on conductor#9 \"A blocker\", in no column of the Board."
  ]

  # The acting budget in seconds (`config :conductor, Conductor.Core.Stops, acting_budget:`).
  @acting_budget Application.compile_env!(:conductor, [Stops, :acting_budget])

  # What Conductor itself runs to end the wait of each Check that gives no-reason (conductor#794): the Command, or the
  # next read of the GitHost Sensor. Past the acting budget such a wait is a real error of Conductor.
  @conductor_ends %{
    # The Engineer opens the pull request: Conductor starts one for each Card in Build. An idle Engineer with no pull
    # request gets `tech-lead-decision` from Rule 17.
    {PullRequestOpen, :fail} => :start_engineer,
    {CommitMatches, :wait} => :git_host_sensor,
    {NoConflicts, :fail} => :update_branch,
    {ReviewNotFailed, :fail} => :fresh_start,
    {EpicTestMatchesFeature, :fail} => :notify_engineer,
    {NoShortcuts, :wait} => :find_shortcuts,
    {CodeReviewPassed, :wait} => :review_code,
    {CommentAnswered, :wait} => :notify_engineer,
    {MasterCurrent, :fail} => :update_branch,
    {PullRequestMerged, :wait} => :merge_pull_request
  }

  # The results that no walk stops at: each Check gives Fail or Wait as its module says, and Shipped runs only after
  # the merge, where its result stops no walk (conductor#514).
  @never [
    {PullRequestOpen, :wait},
    {CommitMatches, :fail},
    {NoConflicts, :wait},
    {ReviewNotFailed, :wait},
    {EpicTestMatchesFeature, :wait},
    {CommentAnswered, :fail},
    {Reversible, :fail},
    {MasterCurrent, :wait},
    {PullRequestMerged, :fail},
    {Shipped, :fail},
    {Shipped, :wait}
  ]

  #   Rule: A green Card that waits its turn has a Stop that names its place, and no Delay (conductor#548)
  #     Given any open Card in Build with green CI and a passed code review, an idle Engineer or none, and any count of
  #     Cards ahead of it in the merge queue of its repo; the merge queue holds no other Card (conductor#630)
  #     When a Clock Fact comes, with any open Stop
  #     Then its Stop is merge-waiting, never conductor-error or no-reason, its text names its place, and it has no time
  #     budget, so it is no Delay; the Build queue ends it
  #   Scenario: A waiting Card shows its place (conductor#548)
  property "a green Card that waits its turn has a Stop that names its place, and no Delay" do
    check all(
            state <- card_state(),
            hook <- member_of([:none, "Stop"]),
            ahead <- integer(1..6),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      state = %{
        state
        | stage: :build,
          closed?: false,
          head: "head-2",
          ci: "success",
          checks: "head-2",
          behind?: true,
          review: "pass",
          hook: hook,
          waiting: []
      }

      view = StopView.of(@card, Map.put(known(state, []), :queued, %{@card => ahead}))
      text = "#{ahead} ahead in the queue"
      changes = Stops.changes(open_stop(open), view, @now)
      seen = inspect({state, ahead, open, changes})

      if open == "merge-waiting" do
        assert changes == [{:text, text}], seen
      else
        assert [{:start, %{cause: "merge-waiting", text: ^text} = stop}] =
                 for({:start, _fields} = start <- changes, do: start),
               seen

        assert Stops.time_left(stop, DateTime.add(@now, 30 * 24 * 3600)) == nil, seen
        assert Known.ender(stop.cause, false) == "build-queue", seen
        refute Stops.needs_action?(stop), seen
      end
    end
  end

  #   Rule: Each Stop names the one Actor who ends it (conductor#650)
  #     Given any Cause, any text of its Stop (a wait that can still end, or one that stalled), and a Stop under or past
  #     its time budget
  #     When the words, the to-do lists, the TechLead's need to act, the Delay comment and the Delay email read it
  #     Then each of them follows `Known.ender/2` of the Stop alone
  #   Scenario: The Owner's own decision emails the Owner (conductor#650)
  property "each Stop names the one Actor who ends it" do
    check all(
            cause <- member_of(["not-acknowledged" | @causes]),
            text <- member_of(@stop_texts),
            delayed? <- boolean(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      stop = %{
        id: 7,
        card: @card,
        cause: cause,
        text: text,
        began_at: DateTime.add(@now, -3600),
        delayed_at: if(delayed?, do: DateTime.add(@now, -60))
      }

      ender = Stops.ender(stop)
      seen = inspect({stop, ender})

      assert ender in ["owner", "tech-lead", "ci", "build-queue", "conductor", "blocker"], seen
      assert ender == Known.ender(cause, ender != Known.ender(cause, false)), seen

      # The Owner never ends a blocked Stop: the blocker does, or the TechLead (conductor#695).
      if cause == "blocked", do: assert(ender in ["blocker", "tech-lead"], seen)

      # The words of the Cause say that the Card waits on a person only when that person ends its Stop.
      words = Stops.words(cause)
      if words =~ "waiting on the Owner", do: assert(ender == "owner", seen)
      if words =~ "waiting on the TechLead", do: assert(ender == "tech-lead", seen)

      # The Owner's list holds a Delay that the Owner ends; the TechLead's list holds each other Stop.
      owner? = delayed? and ender == "owner"

      assert Enum.map(ToDo.for_role([stop], :owner, @now), & &1.ender) ==
               if(owner?, do: [ender], else: [])

      assert Enum.map(ToDo.for_role([stop], :tech_lead, @now), & &1.ender) ==
               if(owner?, do: [], else: [ender])

      # The TechLead acts on its own Stop, and on a machine's Stop past its budget; never on the Owner's or the
      # blocker's.
      assert Stops.needs_action?(stop) ==
               (ender == "tech-lead" or (ender in ["ci", "build-queue", "conductor"] and delayed?)),
             seen

      # Only a Delay that the Owner ends emails the Owner, and its comment says so.
      event = %StopChanged{card: @card, stop: 7, change: :delayed, ender: ender, comment: "c"}
      emails = for %{command: :report_delay} <- CommandPicker.show(event), do: :email
      assert emails == if(ender == "owner", do: [:email], else: []), seen
      assert Stops.alert(stop) =~ "The Owner must act." == (ender == "owner"), seen
    end
  end

  #   Rule: Only the Actor who ends a capacity signal hears of it (conductor#782)
  #     Given any capacity signals, near their budget, past it, with no data or healthy
  #     When the to-do lists and the Events read them
  #     Then only the TechLead's list holds them, each needs the TechLead to act, and no Event of them asks for an email
  property "only the TechLead hears of a capacity signal" do
    check all(
            values <- list_of(float(min: 0.0, max: 120.0), max_length: 5),
            missing <- list_of(member_of(["a", "b"]), max_length: 2),
            max_runs: LawCases.max_runs(1_000)
          ) do
      signals =
        for {value, n} <- Enum.with_index(values),
            do: %{id: "server disk #{n}", kind: :disk, samples: [{1_798_227_000, value}]}

      {kept, events} = Crossings.put(%{}, %{signals: signals, missing: missing})

      assert ToDo.capacity(kept, :owner) == []
      items = ToDo.capacity(kept, :tech_lead)

      assert length(items) ==
               Enum.count(values, &(&1 >= 85 * 0.8)) + length(Enum.uniq(missing)),
             inspect(kept)

      for item <- items do
        assert Stops.ender(item) == "tech-lead", inspect(item)
        assert Stops.needs_action?(item), inspect(item)
      end

      # The EventBus hands an Event of this one field to the subscribers only.
      for event <- events, do: assert(Map.keys(Map.from_struct(event)) == [:shown])
    end
  end

  #   Rule: A spent code review waits on the TechLead in Build and in Review, and never names a place in the merge
  #   queue (conductor#165, conductor#630, conductor#650)
  #     Given any open Card in Build or Review whose walk stops at CodeReviewPassed with Fail, any Engineer that does
  #     not work, any place in the merge queue, and any Build queue
  #     When a Clock Fact comes, with no open Stop
  #     Then no merge-waiting, no-reason or conductor-error Stop starts
  #     And a tech-lead-decision Stop starts, unless the Engineer lost its login, or the Build queue holds the Card in
  #     Build
  #   Scenario: A spent review stops the Card in Build for the TechLead (conductor#630, conductor#650)
  property "a spent code review waits on the TechLead in Build and in Review, and never names a merge-queue place" do
    check all(
            state <- card_state(),
            stage <- member_of([:build, :review]),
            hook <- member_of([:none, "Stop", "Notification", "StopFailure"]),
            ahead <- member_of([nil, 0, 2]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      state = %{
        state
        | stage: stage,
          closed?: false,
          read?: true,
          head: "head-2",
          ci: "success",
          checks: "head-2",
          reported?: true,
          review: "stop",
          hook: hook
      }

      assert %{check: CodeReviewPassed} = entry(state).walk, inspect(state)

      queued = if ahead, do: %{@card => ahead}, else: %{}
      view = StopView.of(@card, Map.put(known(state, []), :queued, queued))
      started = for {:start, %{cause: cause}} <- Stops.changes(nil, view, @now), do: cause
      seen = inspect({state, ahead, started})

      refute Enum.any?(started, &(&1 in ["merge-waiting", "no-reason", "conductor-error"])), seen

      waits_for_engineer? = view.stage == :build and view[:waiting?] == true

      if hook != "StopFailure" and not waits_for_engineer?,
        do: assert(started == ["tech-lead-decision"], seen)
    end
  end

  #   Rule: A turn that ends on an API error is a Stop that the TechLead ends (conductor#746)
  #     Given any open Card in Build that the Sensors read, whatever the Check that stops its walk
  #     When the turn of its Engineer ends on an error that is no lost login, and a Clock Fact comes
  #     Then its one Stop is tech-lead-decision from the time of the hook, and its text names the error
  #   Scenario: The turn of an Engineer ends on a rate limit (conductor#746)
  property "a Card in Build whose Engineer's turn ended on an API error waits on the TechLead" do
    check all(
            state <- card_state(),
            error <- member_of(["rate_limit", "server_error", "unknown"]),
            jobs <- integer(0..2),
            max_runs: LawCases.max_runs(2_000)
          ) do
      state = %{state | stage: :build, closed?: false, read?: true, hook: "UserPromptSubmit"}
      known = known(state, [])
      working = %{known.engineers[@card] | jobs: jobs}
      failed = %EngineerHook{session: @card, hook: "StopFailure", at: @green, error: error}
      engineers = %{@card => EngineerState.next(working, failed)}
      view = StopView.of(@card, %{known | engineers: engineers})

      if view.stage == :build do
        text = "The turn ended on the error #{error}."

        assert [{:start, %{cause: "tech-lead-decision", began_at: @green, text: ^text}}] =
                 Stops.changes(nil, view, @now),
               inspect({state, error, jobs})
      end
    end
  end

  #   Rule: A Card that waits for an Engineer has a Stop that names its place in the build queue, and no Delay
  #   (conductor#575)
  #     Given any Board order of the Build column, any Engineer limit and any count of running Engineers, and an open
  #     Card in Build with no Engineer that the Build queue holds
  #     When a Clock Fact comes, with any open Stop
  #     Then its Stop is engineer-waiting, its text names its place in the waiting list of the Build queue, and it has
  #     no time budget, so it is no Delay; an open engineer-waiting Stop keeps its id and gets the new text
  #     And CommandPicker.admit/1 starts the Cards of that list in that order, so the Card that says "next" starts first
  #   Scenario: Each waiting Card shows On deck and its place (conductor#575)
  property "a Card that waits for an Engineer has a Stop that names its place in the build queue, and no Delay" do
    check all(
            state <- card_state(),
            others <- uniq_list_of(map(integer(1..400), &"conductor##{&1}"), max_length: 6),
            at <- integer(0..length(others)),
            running <- integer(0..4),
            limit <- integer(1..4),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      waiting = List.insert_at(others, at, @card)
      # A branch behind master keeps the walk in Build, whatever its CI.
      state = %{
        state
        | stage: :build,
          closed?: false,
          behind?: true,
          hook: :none,
          waiting: waiting
      }

      view = StopView.of(@card, Map.put(known(state, []), :places, BuildQueue.places(waiting)))
      text = if at == 0, do: "next", else: "#{at} ahead in the build queue"
      changes = Stops.changes(open_stop(open), view, @now)
      seen = inspect({state, at, open, changes})

      if open == "engineer-waiting" do
        assert changes == [{:text, text}], seen
      else
        assert [{:start, %{cause: "engineer-waiting", text: ^text} = stop}] =
                 for({:start, _fields} = start <- changes, do: start),
               seen

        assert Stops.time_left(stop, DateTime.add(@now, 30 * 24 * 3600)) == nil, seen
        refute Stops.needs_action?(stop), seen
      end

      # The place comes from the same list that starts the Engineers: the free Engineers go to its top Cards, in order.
      started =
        for %{command: :start_engineer, card: card} <-
              CommandPicker.admit(%{
                waiting: waiting,
                running: running,
                limit: limit,
                merging: []
              }),
            do: card

      assert started == Enum.take(waiting, max(limit - running, 0)), seen
    end
  end

  #   Rule: A Card whose Engineer keeps dying waits in no queue, and its Stop asks the TechLead (conductor#654)
  #     Given any Board order of the Build column, and an open Card in Build with no Engineer whose Engineer the Build
  #     queue names as one that keeps dying
  #     When a Clock Fact comes, with any open Stop
  #     Then its Stop is engineer-keeps-dying, which the TechLead ends and which needs the TechLead to act
  #     And CommandPicker.admit/1 starts no Engineer of it, as the Build queue does not hold it
  #   Scenario: An Engineer dies again and again (conductor#654)
  property "a Card whose Engineer keeps dying waits in no queue, and its Stop asks the TechLead" do
    check all(
            state <- card_state(),
            others <- uniq_list_of(map(integer(1..400), &"conductor##{&1}"), max_length: 6),
            running <- integer(0..4),
            limit <- integer(1..4),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      # A branch behind master keeps the walk in Build, whatever its CI. A code review that spent its fix tries waits
      # on the TechLead too, by its own Cause, so the review passed.
      state = %{
        state
        | stage: :build,
          closed?: false,
          behind?: true,
          hook: :none,
          review: "pass",
          waiting: others
      }

      known =
        known(state, [])
        |> Map.put(:places, BuildQueue.places(others))
        |> Map.put(:dying, [@card])

      changes = Stops.changes(open_stop(open), StopView.of(@card, known), @now)
      seen = inspect({state, open, changes})

      if open == "engineer-keeps-dying" do
        assert changes == [], seen
      else
        assert [{:start, %{cause: "engineer-keeps-dying"} = stop}] =
                 for({:start, _fields} = start <- changes, do: start),
               seen

        assert Stops.ender(stop) == "tech-lead", seen
        assert Stops.needs_action?(stop), seen
      end

      started =
        for %{command: :start_engineer, card: card} <-
              CommandPicker.admit(%{waiting: others, running: running, limit: limit, merging: []}),
            do: card

      refute @card in started, seen
    end
  end

  #   Rule: A red CI whose failed jobs each name an Owner step waits on the Owner (conductor#674)
  #     Given any open Card in Build whose newest commit has red CI, read since its Engineer's newest hook, whose
  #     Engineer is idle or has no session, any failed jobs of that commit, each with or without an Owner step, and
  #     any open Stop
  #     When a Clock Fact comes
  #     Then the Card waits on the Owner, with a Stop whose text names each step, when every failed job names one
  #     And it waits on the Engineer's fix of the red CI otherwise
  #   Scenario: The PR rules job waits for the Owner's write review (conductor#674)
  #   Scenario: A red job with no Owner step (conductor#674)
  property "a red CI whose failed jobs each name an Owner step waits on the Owner, and each other red CI on the Engineer" do
    check all(
            state <- card_state(),
            jobs <- list_of(failed_job(), max_length: 3),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      state = %{
        state
        | stage: :build,
          closed?: false,
          head: "head-2",
          ci: "failure",
          checks: "head-2",
          reported?: true,
          behind?: false,
          review: nil,
          hook: if(state.hook in [:none, nil], do: :none, else: "Stop"),
          waiting: [],
          read?: true
      }

      state = Map.put(state, :jobs, jobs)

      steps = for %{owner_step: step} <- jobs, do: step
      owner? = jobs != [] and Enum.all?(steps, &is_binary/1)
      cause = if owner?, do: "owner-decision", else: "ci-failed"

      changes = Stops.changes(open_stop(open), StopView.of(@card, known(state, [])), @now)
      starts = for {:start, stop} <- changes, do: stop
      seen = inspect({state, open, changes})

      if open == cause do
        assert starts == [], seen
      else
        assert [%{cause: ^cause} = stop] = starts, seen

        if owner?,
          do: assert(stop.text == steps |> Enum.uniq() |> Enum.join("\n"), seen)

        assert Stops.ender(stop) == if(owner?, do: "owner", else: "tech-lead"), seen
      end
    end
  end

  #   Scenario: A merge that Conductor ran gives no merge-not-run Stop
  #   Scenario: An unread Build queue starts no Stop
  #   Scenario: A required-checks Fact of an older commit is unknown
  property "no Stop contradicts a finished Command, and an unread Fact never says nothing to wait on" do
    check all(
            state <- card_state(),
            runs <- list_of(done_job(), max_length: 4),
            seen? <- boolean(),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      # The newest Engineers Fact came after the runs, or before them.
      seen_at = if seen?, do: @now, else: DateTime.add(@green, -7200)
      view = StopView.of(@card, known(state, runs, seen_at))

      started =
        for {:start, %{cause: cause}} <- Stops.changes(open_stop(open), view, @now), do: cause

      if merged?(runs, state) and stage(state) == :review,
        do:
          assert(
            started -- ["merge-not-run", "owner-decision", "no-reason"] == started,
            inspect({state, runs})
          )

      if not (ending?(runs) and seen?),
        do: refute("session-not-ended" in started, inspect({state, runs}))

      if state.waiting == :unknown or stale?(state),
        do: refute("no-reason" in started, inspect({state, runs}))

      # A pull request that no read since the idle Engineer's newest hook names is unknown (conductor#542).
      if not state.read? and state.head == nil and state.hook == "Stop",
        do: refute("owner-decision" in started, inspect({state, runs}))
    end
  end

  #   Rule: A restart gives the same Stops (conductor#545)
  #     Given any Facts of a Card, any done jobs of its Commands in the job queue, and any open Stop
  #     When the StopRecorder gives the view after a warm start, which took the runs of those Commands, and after an
  #     empty start, each after the same Engineers Fact
  #     Then the Card gets the same changes of its Stops
  #   Scenario: A restart while a merge is done but not read
  #   Scenario: A restart while a Card waits on Conductor's next Command
  #   Scenario: A restarted Engineer ends the ask to end its session
  property "a restart gives the same Stops" do
    check all(
            state <- card_state(),
            runs <- list_of(done_job(), max_length: 4),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      fact = %{engineers: Map.values(engineers(state))}

      # The warm StopRecorder took each run of the Commands, as ObanUniqueJob logs it, before the Clock Fact; the empty
      # one starts with nothing.
      warm =
        Enum.reduce(runs, recorder(), fn job, stops ->
          {_result, stops, _columns} = StopRecorder.log_action(stops, logged(job))
          stops
        end)

      [warm, empty] =
        for stops <- [warm, recorder()],
            do: %{stops | now: @green} |> StopRecorder.keep_engineers(fact) |> Map.put(:now, @now)

      # The runs left no trace in the StopRecorder, so both give the view the same time of the newest Engineers Fact.
      seen = inspect({state, runs, open})
      assert warm == empty, seen

      [warm_view, empty_view] =
        for stops <- [warm, empty],
            do: StopView.of(@card, known(state, runs, stops.engineers_at))

      assert Stops.changes(open_stop(open), warm_view, @now) ==
               Stops.changes(open_stop(open), empty_view, @now),
             seen
    end
  end

  # A StopRecorder with no Fact yet (`StateKeeper.StopRecorder.new/0`), less the saved session states, which the start
  # reads from a table: the law reads no table.
  defp recorder,
    do: %{
      engineers: [],
      sessions: %{},
      session_ids: %{},
      cleaned_on: nil,
      shown: MapSet.new(),
      now: nil,
      deploy_failed: nil,
      today: nil,
      scores: %{},
      sensors: %{},
      to_do: ToDoRecorder.new(),
      engineers_at: nil,
      refusals: %{},
      ordered?: false
    }

  # The run of the done job `job` as ObanUniqueJob logs it (`ObanUniqueJob.Log`).
  defp logged(job),
    do: %{
      card: @card,
      command: job.command,
      reason: "A law runs it.",
      result: job.result || "done",
      args: %{"head" => job.head}
    }

  #   Rule: An unread merge budget starts no merge-not-run Stop (conductor#537)
  #     Given a green Card in Review that nobody merges, long past each budget, with any Engineer hook and open Stop
  #     When a Clock Fact comes before the Measures Sensor reads the merges from Gitea
  #     Then no Stop starts, and an open merge-not-run Stop stays; a known budget starts one
  property "an unknown merge budget starts no merge-not-run Stop" do
    check all(
            state <- green_in_review(),
            open <- member_of([nil | @causes]),
            budget <- member_of([:unknown, 600]),
            max_runs: LawCases.max_runs(100)
          ) do
      known = %{known(state, []) | merge_budget: budget}

      changes =
        Stops.changes(open_stop(open), StopView.of(@card, known), DateTime.add(@now, 3600))

      started = for {:start, %{cause: cause}} <- changes, do: cause

      case {budget, open} do
        {:unknown, _open} -> assert started == [], inspect({state, open})
        {600, nil} -> assert "merge-not-run" in started, inspect({state, open})
        _known -> :ok
      end

      if budget == :unknown and open == "merge-not-run", do: assert(changes == [], inspect(state))
    end
  end

  #   Rule: A Fact that the StateKeeper did not read since the Card's newest write is unknown (conductor#600)
  #     Given any Facts of a Card, and an Engineer's hook or a done Command of the Card after its newest read
  #     When a Clock Fact comes, with any open Stop
  #     Then no Stop of a Cause of the Card's Facts starts, but the owner-decision of an Engineer on a dialog
  property "an unread Card starts no Stop from its Facts" do
    check all(
            state <- card_state(),
            write <- member_of([:hook, :command]),
            hook <- member_of(["Stop", "StopFailure", "Notification", "UserPromptSubmit", nil]),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      {state, acted} =
        case write do
          :hook ->
            {%{state | hook: hook, read?: false}, %{}}

          :command ->
            {%{state | read?: false}, %{@card => %{command: "review_code", at: @green}}}
        end

      view = StopView.of(@card, %{known(state, []) | acted: acted})
      changes = Stops.changes(open_stop(open), view, @now)
      seen = inspect({state, write, open, changes})
      assert view.unread?, seen

      for {:start, %{cause: cause}} <- changes,
          not (cause == "owner-decision" and state.hook == "Notification"),
          do: refute(cause in @of_facts, seen)
    end
  end

  #   Scenario: Conductor starts empty while a Stop is open
  #   Scenario: The Board Sensor reads the Card
  property "an unread Card keeps its open Stop, and the read of its Facts keeps its id" do
    check all(
            state <- card_state(),
            open <- member_of(@causes),
            max_runs: LawCases.max_runs(2_000)
          ) do
      read = StopView.of(@card, known(state, []))
      unread = StopView.of(@card, %{known(state, []) | cards: %{}})
      seen = inspect({state, open})

      # Any open Stop of a Card with no Facts stays: no start, and no end but the end of a refusal that the Engineer's
      # hooks moved past (conductor#512), which reads no Card Fact.
      for change <- Stops.changes(open_stop(open), unread, @now),
          do: assert({:end, @now, "engineer"} = change, seen)

      # The Stop that the Card's Facts give stays open over a start with no Facts and the read that follows.
      for {:start, %{cause: cause, began_at: began_at}} <- Stops.changes(nil, read, @now) do
        stop = %{cause: cause, began_at: began_at}
        assert Stops.changes(stop, unread, @now) == [], seen

        assert for({:end, _at, _by} = ended <- Stops.changes(stop, read, @now), do: ended) == [],
               seen
      end
    end
  end

  #   Rule: A restart changes no stopped state and sends no alert again (conductor#649)
  #     Given any Facts of a Card, any done Command, and any open Stop
  #     When a Clock Fact comes after a start, and the Sensors read only a part of the Card: the GitHost Sensor sent
  #       some of its Facts, and the Board Sensor did not send its column yet
  #     Then no Stop ends and none starts that the whole read would not end or start
  #   Scenario: A Deploy keeps an open Stop
  #   Scenario: The law of a partial read runs on many cases (conductor#703)
  #     Given the master with this change
  #     When the developer runs the law with 50,000 cases (`LAW_CASES=50000`)
  #     Then it passes
  property "a partial read after a start ends and starts no Stop that a whole read would not" do
    check all(
            state <- card_state(),
            unread <- list_of(member_of(@read_facts), max_length: 6),
            acted <- acted(),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      assert_partial_read(state, unread, acted, open)
    end
  end

  # The case that failed by chance (conductor#703, seed 2, case 53,976): the Engineer moved past a refusal, and the
  # merge budget of its green Card ended one second before the Clock Fact. The whole read ends the guard-refused Stop at
  # the end of the budget. The partial read has no column, so it does not know that time, and ends the Stop at the
  # Clock Fact.
  test "a partial read ends the Stop of a refusal later than a whole read that knows when the next Stop began" do
    state = %{
      stage: :build,
      head: "head-2",
      ci: "success",
      checks: "head-2",
      reported?: true,
      behind?: false,
      review: "pass",
      hook: nil,
      waiting: :unknown,
      closed?: false,
      green?: true,
      read?: true
    }

    {partial, whole} = assert_partial_read(state, [], nil, "guard-refused")
    over = DateTime.add(@green, 600)

    assert partial == [{:end, @now, "engineer"}]
    assert [{:end, ^over, "engineer"}, {:start, %{cause: "merge-not-run"}}] = whole
  end

  # The changes of the open Stop `open` after a partial read, which lacks the column and the Facts `unread`, and after a
  # whole read. Each start of the partial read is a start of the whole read. Each end has the same ender as the end of
  # the whole read. It is never earlier: only the whole read can know that the next state began before the Clock Fact.
  defp assert_partial_read(state, unread, acted, open) do
    known = known(state, acted_jobs(acted))
    whole = Stops.changes(open_stop(open), StopView.of(@card, known), @now)

    # The Facts that the Sensors sent so far: no column, as the Board Sensor sends it last.
    facts = Map.drop(entry(state).facts, [:column | unread])
    {walk, results} = Lifecycle.walk(@card, facts, %{})
    partial_entry = %{facts: facts, walk: walk, results: results, read_at: nil}
    partial = StopView.of(@card, %{known | cards: %{@card => partial_entry}})

    changes = Stops.changes(open_stop(open), partial, @now)
    seen = inspect({state, unread, acted, open, changes, whole})
    for change <- changes, do: assert(Enum.any?(whole, &same_change?(change, &1)), seen)
    {changes, whole}
  end

  defp same_change?({:end, at, by}, {:end, whole_at, by}), do: not DateTime.before?(at, whole_at)
  defp same_change?(change, whole), do: change == whole

  #   Scenario: Conductor acts after a failed code review
  #   Scenario: The Engineer waits on its own background test run
  #   Scenario: An Engineer has just started (conductor#496)
  #   Scenario: A branch update has just finished (conductor#496)
  #   Scenario: A Card has just moved into Build (conductor#496)
  #   Scenario: Conductor restarts while a job has no status (conductor#533)
  #   Scenario: Conductor restarts while an Engineer starts (conductor#533)
  property "no Card state falls to no-reason" do
    check all(
            state <- one_of([card_state(), no_ci_state()]),
            jobs <- member_of([0, 1]),
            acting <- member_of([nil, :fresh, :hangs]),
            hook_age <- integer(0..3600),
            acted <- acted(),
            open <- member_of([nil | @causes]),
            no_ci_for <- member_of([nil, 60, 3600]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      # The time of the newest push comes from the Git host (conductor#533). The newest Command and the time of the
      # newest start come from Oban's jobs table: a done start of the Engineer is a completed start job.
      state = Map.put(state, :pushed_age, no_ci_for)

      view =
        @card
        |> StopView.of(known(state, acted_jobs(acted)))
        |> Map.update!(:engineer, &with_jobs(&1, jobs, hook_age))
        |> Map.put(:acting, acting(acting))

      starts = for {:start, fields} <- Stops.changes(open_stop(open), view, @now), do: fields
      started = for %{cause: cause} <- starts, do: cause

      seen = inspect({state, jobs, acting, hook_age, acted, open, no_ci_for})
      refute "no-reason" in started, seen

      # A Stop's Cause matches the Check that stops the walk (conductor#531): only a walk that stops at
      # RequiredChecksReported, CIEnded or CIGreen gives a Stop of CI.
      if entry(state).walk[:check] not in [RequiredChecksReported, CIEnded, CIGreen],
        do: refute(Enum.any?(started, &(&1 in ["ci-running", "ci-failed"])), seen)

      # Each stopped state is true now and names someone who can end it (conductor#516): a wait past its time reaches
      # the TechLead's to-do list.
      for stop <- starts do
        assert Known.ender(stop.cause, past_wait?(stop, view)) != nil, seen

        # A lost login names Conductor, which restarts the Engineer once, and the TechLead after that restart
        # (conductor#564).
        if stop.cause == "logged-out",
          do:
            assert(
              Known.ender(stop.cause, past_wait?(stop, view)) == "conductor" ==
                not Stops.needs_action?(%{cause: stop.cause, text: stop.text}),
              seen
            )

        if past_wait?(stop, view),
          do: assert(Stops.needs_action?(%{cause: stop.cause, text: stop.text}), seen)
      end

      # A Command still running in Review gives no Stop of a merge or of Conductor within the acting budget
      # (conductor#516).
      if stage(state) == :review and not state.closed? and acting == :fresh,
        do:
          refute(
            Enum.any?(started, &(&1 in ["merge-not-run", "conductor-error", "no-reason"])),
            seen
          )

      # An idle Engineer with a background job waits on no person, and with no Command that fails or hangs. A code
      # review that spent its fix tries still waits on the Owner (Rule 7, conductor#165), whatever the Engineer runs.
      if jobs > 0 and state.hook == "Stop" and acting == nil and
           entry(state).walk[:check] != CodeReviewPassed,
         do: refute("owner-decision" in started, inspect({state, hook_age}))

      # The moments after a Command name their waiter (conductor#496): within the acting budget from the Card's newest
      # Command, no Rule falls back to conductor-error.
      if fresh?(acted) and acting != :hangs, do: refute("conductor-error" in started, seen)

      # An Engineer that has just started waits on itself: no Stop within the start budget.
      if just_started?(state, acted) and acting != :hangs, do: assert(started == [], seen)

      # A pull request whose head has no CI status waits on CI.
      if no_ci_yet?(state) and acting == nil,
        do: refute(Enum.any?(started, &(&1 in ["no-reason", "conductor-error"])), seen)

      # A Card that has just moved into Build, with no pull request and no Engineer, waits on Conductor: no Stop.
      if just_moved?(state, acted) and acting != :hangs, do: assert(started == [], seen)
    end
  end

  #   Rule: "No CI started" means CI stopped (conductor#673)
  #     Given an open Card in Build whose idle Engineer's walk stops at a required check with no status, any push time,
  #     a required check that still runs or none, and any newest end of a required check or none
  #     When a Clock Fact comes, with no open Stop
  #     Then a ci-running Stop says "No CI started" only when no required check runs and the wait passed after the
  #     later of the push and the newest end; it says so then, and the TechLead ends it
  #   Scenario: The e2e job waits behind the other jobs of a running run (conductor#673)
  #   Scenario: CI really stopped (conductor#673)
  #   Scenario: One check never starts after the others end (conductor#673)
  property "a Stop says No CI started only when no required check runs, a wait after the newest end" do
    check all(
            state <- no_ci_state(),
            running <- member_of([[], ["e2e"]]),
            pushed_age <- integer(0..3600),
            ended_age <- one_of([constant(nil), integer(0..3600)]),
            max_runs: LawCases.max_runs(500)
          ) do
      state =
        Map.merge(state, %{
          hook: "Stop",
          read?: true,
          reported?: false,
          pushed_age: pushed_age,
          running: running,
          ended_age: ended_age
        })

      if entry(state).walk[:check] == RequiredChecksReported do
        view = StopView.of(@card, known(state, []))
        starts = for {:start, fields} <- Stops.changes(nil, view, @now), do: fields

        no_ci =
          Enum.filter(starts, &String.starts_with?(&1.text || "", "No CI started on commit "))

        # The newest of the push and the end, as an age: the smaller age is the later time.
        since = min(pushed_age, ended_age || pushed_age)
        due? = running == [] and since >= 600
        seen = inspect({state, starts})

        if due? do
          assert [%{cause: "ci-running"} = stop] = no_ci, seen
          assert Known.ender(stop.cause, past_wait?(stop, view)) == "tech-lead", seen
        else
          assert no_ci == [], seen
        end
      end
    end
  end

  #   Rule: Conductor is late from the end of one acting budget (conductor#536)
  #     Given any Card state, any Command in flight and any newest Command
  #     When a conductor-error Stop starts from a wait: a Command in flight, or no Command while the Card waits on
  #     Conductor's next Command
  #     Then it starts at the end of the acting budget from that wait's start
  #   Scenario: A Command hangs (conductor#536)
  #   Scenario: A Card waits on Conductor's next Command too long (conductor#536)
  property "Conductor is late from the end of one acting budget" do
    check all(
            {state, view} <- one_of([stop_view(), wait_view()]),
            later <- member_of([0, 300, 700, 3600]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      now = DateTime.add(@now, later)
      seen = inspect({state, view, later})

      for {:start, %{cause: "conductor-error"} = stop} <- Stops.changes(nil, view, now),
          view.conductor_error == nil do
        assert stop.began_at == DateTime.add(wait_start(view), @acting_budget), seen

        assert DateTime.compare(stop.began_at, now) != :gt, seen
      end
    end
  end

  # A Card state through the whole path of a Clock Fact (`StateKeeper.StopView.of/2`): a Card that the StateKeeper
  # read, with a known Build queue, any Engineer, any newest Command and any Command in flight.
  defp stop_view do
    gen all(
          state <- one_of([card_state(), no_ci_state()]),
          acting_age <- one_of([constant(nil), member_of([60, 599, 600, 601, 3600])]),
          hook_age <- integer(0..3600),
          acted <- acted()
        ) do
      state = %{
        state
        | read?: true,
          waiting: if(state.waiting == :unknown, do: [], else: state.waiting)
      }

      {state, read_view(state, acted, hook_age, acting_age)}
    end
  end

  # The view of `state` through `StateKeeper.StopView.of/2`, with its newest Command, the age of the Engineer's newest
  # hook and the age of the Command in flight.
  defp read_view(state, acted, hook_age, acting_age) do
    @card
    |> StopView.of(known(state, acted_jobs(acted)))
    |> Map.update!(:engineer, &with_jobs(&1, 0, hook_age))
    |> Map.put(:acting, acting_since(acting_age))
  end

  # The view of a Card that no Rule names (`Conductor.Core.Stops.view/0`): a Card in Build or Review whose walk stops
  # at no Check that names a Cause, with an idle Engineer or none, and with or without a Command in flight. The
  # whole path above rarely gives one, as most generated Facts name a Cause.
  defp wait_view do
    gen all(
          stage <- member_of([:build, :review]),
          engineer <- idle_engineer(),
          acted <- moved(),
          acting <- in_flight()
        ) do
      {:wait, waiting_card(stage, engineer, acted, acting)}
    end
  end

  # The view of a Card whose idle Engineer, or none, waits on a green pull request, and whose walk names no Cause.
  defp waiting_card(stage, engineer, acted, acting),
    do: %{
      stage: stage,
      over: nil,
      ci: "success",
      pull: 12,
      engineer: engineer,
      green_since: nil,
      conductor_error: nil,
      stopped_at: nil,
      waiting?: false,
      acted: acted,
      acting: acting
    }

  # An Engineer that ended its turn up to an hour before @now, or none.
  defp idle_engineer, do: one_of([constant(nil), map(integer(0..3600), &idle_engineer/1)])

  defp idle_engineer(age),
    do: %Engineer{
      card: @card,
      session: "card-conductor-491",
      hook: "Stop",
      at: DateTime.add(@now, -age)
    }

  # The Card's newest Command that moves it, done within or past the acting budget, or none.
  defp moved, do: one_of([constant(nil), map(member_of([5, 599, 600, 1200]), &moved/1)])

  defp moved(age), do: %{command: "move_card", at: DateTime.add(@now, -age)}

  #   Rule: A Stop that no person ends names the ender of its Cause (conductor#536)
  #     Given any Card state and any open Stop whose Cause CI, the Build queue or Conductor ends (`Known.ender/2`)
  #     When a Clock Fact ends that Stop, and no prompt, no dialog answer and no close of the Card ends it
  #     Then the Stop names the ender of its Cause
  #   Scenario: CI ends the wait (conductor#536)
  property "a Stop that no person ends names the ender of its Cause" do
    machine_causes =
      for cause <- @causes,
          Known.ender(cause, false) in ["ci", "build-queue", "conductor"],
          do: cause

    check all(
            state <- one_of([card_state(), no_ci_state()]),
            open <- member_of(machine_causes),
            acting <- member_of([nil, :fresh, :hangs]),
            hook_age <- integer(0..3600),
            acted <- acted(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      view =
        @card
        |> StopView.of(known(state, acted_jobs(acted)))
        |> Map.update!(:engineer, &with_jobs(&1, 0, hook_age))
        |> Map.put(:acting, acting(acting))

      prompt? = match?(%Engineer{hook: "UserPromptSubmit"}, view.engineer)
      seen = inspect({state, open, acting, hook_age, acted})

      for {:end, _at, by} <- Stops.changes(open_stop(open), view, @now),
          view.over == nil and not prompt?,
          do: assert(by == Known.ender(open, false), seen)
    end
  end

  #   Rule: A ci-running Stop stays open until CI ends or a newer push comes (conductor#747)
  #     Given any open Card whose walk stops at a Check of CI, with an open ci-running Stop and no push after its start
  #     When the Engineer works, and Conductor runs a Command within the acting budget or none
  #     Then the Stops change nothing
  #   Scenario: A Comment comes while CI runs (conductor#747)
  #   Scenario: Conductor runs a Command while CI runs (conductor#747)
  property "a ci-running Stop stays open while the Engineer works, with no newer push" do
    check all(
            state <- waits_on_ci(),
            hook <- member_of(["UserPromptSubmit", "PostToolUse"]),
            stop_age <- integer(0..7200),
            older <- one_of([constant(nil), integer(0..3600)]),
            hook_age <- integer(0..7200),
            acting <- member_of([nil, :fresh]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      state = Map.merge(state, %{hook: hook, pushed_age: older && stop_age + older})
      view = ci_view(state, hook_age, acting)
      open = %{cause: "ci-running", began_at: DateTime.add(@now, -stop_age), text: "Pushed."}

      assert Stops.changes(open, view, @now) == [],
             inspect({state, stop_age, hook_age, acting})
    end
  end

  #   Rule: Each push ends one ci-running Stop at most (conductor#747)
  #     Given the same Card with a push after the start of its Stop, whose CI runs
  #     When Clock Facts come, each with an Engineer that works or is idle, and a Command in flight or none
  #     Then the first one ends the Stop at the time of the push, and no later one ends the Stop after it
  #   Scenario: The Engineer pushes again (conductor#747)
  property "a newer push ends a ci-running Stop once" do
    check all(
            state <- waits_on_ci(),
            pushed_age <- integer(0..3600),
            before <- integer(1..3600),
            steps <-
              list_of(
                tuple({
                  member_of(["UserPromptSubmit", "PostToolUse", "Stop"]),
                  integer(0..7200),
                  member_of([nil, :fresh])
                }),
                min_length: 1,
                max_length: 6
              ),
            max_runs: LawCases.max_runs(1_000)
          ) do
      # CI runs, and the Card is read, so each idle Engineer waits on CI.
      state =
        Map.merge(state, %{ci: "pending", read?: true, waiting: [], pushed_age: pushed_age})

      pushed = DateTime.add(@now, -pushed_age)
      open = %{cause: "ci-running", began_at: DateTime.add(pushed, -before), ended_at: nil}

      stops =
        for {hook, hook_age, acting} <- steps, reduce: [open] do
          stops ->
            view =
              %{state | hook: hook}
              |> ci_view(hook_age, acting)
              |> Map.put(:ended_at, last_end(stops))

            current = Enum.find(stops, &(&1.ended_at == nil))
            apply_changes(stops, current, Stops.changes(current, view, @now))
        end

      seen = inspect({state, before, steps, stops})
      assert [%{ended_at: ^pushed} | later] = stops, seen
      assert length(later) <= 1, seen

      for stop <- later do
        assert %{cause: "ci-running", ended_at: nil} = stop, seen
        refute DateTime.before?(stop.began_at, pushed), seen
      end
    end
  end

  # An open Card whose walk stops at a Check of CI: its CI has no status or runs, or a required check has no status.
  defp waits_on_ci do
    card_state()
    |> map(&%{&1 | stage: :build, closed?: false, head: "head-2", checks: "head-2"})
    |> bind(fn state ->
      map(member_of([:build, :review]), &%{state | stage: &1})
    end)
    |> filter(&(entry(&1).walk[:check] in [RequiredChecksReported, CIEnded]))
  end

  # The view of `state` at @now, with the Engineer's newest hook `hook_age` seconds before, and a Command in flight or
  # none.
  defp ci_view(state, hook_age, acting) do
    @card
    |> StopView.of(known(state, []))
    |> Map.update!(:engineer, &with_jobs(&1, 0, hook_age))
    |> Map.put(:acting, acting(acting))
  end

  # The start of the wait of a Card: the queue of its Command in flight, or else the later of its state's start (the
  # Engineer's newest hook) and its newest Command.
  defp wait_start(%{acting: %{since: since}}), do: since

  defp wait_start(view),
    do: latest([view.engineer && view.engineer.at, view.acted && view.acted.at])

  # The latest of `times`, which may hold nil.
  defp latest(times), do: times |> Enum.reject(&is_nil/1) |> Enum.max(DateTime)

  # A Command in flight, queued within or past the acting budget, or none.
  defp in_flight, do: map(member_of([nil, 60, 599, 600, 601, 3600]), &acting_since/1)

  # A Command in flight, queued `age` seconds before the Clock Fact; none for nil.
  defp acting_since(nil), do: nil
  defp acting_since(age), do: %{command: "fresh_start", since: DateTime.add(@now, -age)}

  #   Rule: A Card that the walk stops has an open Stop (conductor#531)
  #     Given any Facts of a Card in Build or Review whose walk stops at a Check, and its Engineer idle, asking, logged
  #     out or gone
  #     When no Command of the Card is queued, or one runs past the acting budget, and each budget passed
  #     Then the Card has an open Stop, at the latest one acting budget after it leaves an open Stop of another Cause
  #     than conductor-error: its wait on Conductor starts at the Clock Fact that first shows it (conductor#649)
  #   "Any Facts" has one limit: the property leaves out an Engineer that works and an Engineer that sent no hook yet.
  #   That Engineer moves the Card itself, so its Card needs no Stop. The job queue holds the Card's newest done
  #   Command, such as the start of its Engineer: the Stops time a Card that waits on Conductor from it, as Conductor's
  #   start is no time of the Card (conductor#545).
  property "a Card in Build or Review whose walk stops at a Check has an open Stop" do
    check all(
            state <- card_state(),
            hook <- member_of([:none, "Stop", "Notification", "StopFailure"]),
            acting <- member_of([nil, :hangs]),
            acted <- filter(acted(), &(&1 != nil)),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      # The Facts of an open Card on the Board that the Sensors read, in a column after Draft.
      state = %{
        state
        | hook: hook,
          closed?: false,
          read?: true,
          stage: if(state.stage in [:draft, :done], do: :build, else: state.stage),
          waiting: if(state.waiting == :unknown, do: [], else: state.waiting)
      }

      walk = entry(state).walk

      if walk.stage in [:build, :review] and walk[:check] != nil do
        view =
          @card
          |> StopView.of(known(state, acted_jobs(acted)))
          |> Map.put(:acting, acting(acting))

        # A day later, each budget passed.
        day = DateTime.add(@now, 24 * 3600)
        changes = Stops.changes(open_stop(open), view, day)
        seen = inspect({state, acting, open, changes})
        stop = open_after(open_stop(open), changes) || (open && late_stop(view, day))
        refute stop == nil, seen
      end
    end
  end

  # Unit: the Lean law NoStateFallsToNoReason names each Check in its own list. This test reads the walk's list, so a
  # new Check that gives a Cause of CI fails here too (conductor#531).
  test "Known.waits_on/2 gives a Cause of CI only for a Check of CI, for each Check of the walk" do
    for check <- [nil | Lifecycle.checks()], result <- [nil, :pass, :fail, :wait] do
      cause = Known.waits_on(check, result)
      seen = inspect({check, result, cause})
      if cause == "ci-running", do: assert(check in [RequiredChecksReported, CIEnded], seen)
      if cause == "ci-failed", do: assert(check == CIGreen, seen)

      # no-reason is no Cause: `Known.named/2` gives the Card that no Check names its Cause (conductor#536).
      assert cause == "no-reason" or cause in @causes, seen
    end
  end

  #   Rule: The Rules give each new state its waiter (conductor#794)
  #     Given each Check of BuildToReview and ReviewToDone, with each result that stops a walk
  #     When `Known.waits_on/2` gives no-reason, which becomes `conductor-error` past the acting budget
  #     Then @conductor_ends names what Conductor itself runs to end that wait
  #   A new Check fails here until it has a Cause of its own, or a line of @conductor_ends.
  test "a Check that no Command of Conductor ends never gives no-reason" do
    unnamed =
      for check <- Enum.uniq(BuildToReview.checks() ++ ReviewToDone.checks()),
          result <- [:fail, :wait],
          {check, result} not in @never,
          Known.waits_on(check, result) == "no-reason",
          do: {check, result}

    assert Enum.sort(unnamed) == Enum.sort(Map.keys(@conductor_ends))

    # Each line names a real Command, and a Check with a fix Command names that one.
    for {{check, _result} = stop, by} <- @conductor_ends do
      assert by == :git_host_sensor or by in CommandNames.all(), inspect(stop)
      assert check.fix() in [nil, by], inspect(stop)
    end
  end

  # Unit (conductor#794): only the Engineer ends a draft or a shortcut tag that stays.
  test "a Check that only the Engineer ends gives tech-lead-decision" do
    for result <- [nil, :pass, :fail, :wait],
        do: assert(Known.waits_on(NotDraft, result) == "tech-lead-decision")

    assert Known.waits_on(NoShortcuts, :fail) == "tech-lead-decision"
    assert Known.waits_on(NoShortcuts, :wait) == "no-reason"
  end

  # The Stop that starts one acting budget after the Card left its open Stop at `left` (conductor#649), or nil.
  defp late_stop(view, left),
    do:
      open_after(nil, Stops.changes(nil, Map.put(view, :ended_at, left), DateTime.add(left, 600)))

  # The open Stop after `changes` to `open`.
  defp open_after(open, changes) do
    Enum.reduce(changes, open, fn
      {:end, _at, _by}, _open -> nil
      {:start, fields}, _open -> fields
      {:text, _text}, open -> open
    end)
  end

  #   Scenario: A new Stop never starts before the open Stop ends
  property "no two Stops of one Card overlap" do
    check all(
            steps <-
              list_of(
                tuple({card_state(), integer(1..900), integer(0..1800), boolean()}),
                min_length: 2,
                max_length: 12
              ),
            max_runs: LawCases.max_runs(500)
          ) do
      stops = run(steps)

      for %{began_at: began, ended_at: ended} <- stops,
          ended != nil,
          do: assert(DateTime.compare(ended, began) != :lt, inspect(stops))

      for [before, next] <- Enum.chunk_every(stops, 2, 1, :discard),
          do: assert(DateTime.compare(next.began_at, before.ended_at) != :lt, inspect(stops))
    end
  end

  #   Scenario: A new Stop (conductor#528)
  property "a Stop holds no engineer and no last_hook" do
    check all(
            state <- one_of([card_state(), no_ci_state()]),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(1_000)
          ) do
      view = StopView.of(@card, known(state, []))

      for {:start, fields} <- Stops.changes(open_stop(open), view, @now),
          do:
            assert(Map.keys(fields) |> Enum.sort() == [:began_at, :cause, :text], inspect(fields))
    end
  end

  #   Scenario: The Engineer is stuck on a refusal
  #   Scenario: The Engineer moves past the refusal
  property "no Card is stopped by a refusal that the Engineer moved past" do
    check all(
            state <- card_state(),
            hooks <- list_of(hook(), max_length: 8),
            open <- member_of([nil | @causes]),
            max_runs: LawCases.max_runs(2_000)
          ) do
      engineer =
        hooks
        |> Enum.with_index(1)
        |> Enum.reduce(nil, fn {hook, seq}, engineer ->
          EngineerState.next(engineer, hook_fact(hook, seq))
        end)
        |> then(&(&1 && %{&1 | session: "card-conductor-491"}))

      view =
        @card
        |> StopView.of(%{
          known(state, [])
          | engineers: if(engineer, do: %{@card => engineer}, else: %{})
        })
        |> Map.put(:acting, nil)

      started =
        for {:start, %{cause: cause}} <- Stops.changes(open_stop(open), view, @now), do: cause

      kept? = open == "guard-refused" and Stops.changes(open_stop(open), view, @now) == []
      seen = inspect({state, hooks, open})

      if refused?(hooks) and moved_past?(hooks) do
        refute "guard-refused" in started, seen
        refute kept?, seen
      end

      if refused?(hooks) and not moved_past?(hooks) and open_build?(state),
        do: assert(started == ["guard-refused"] or kept?, seen)
    end
  end

  # The name and the fields of each hook of `hook/0` but the refusal.
  @hooks %{
    stop: {"Stop", [text: "Done."]},
    idle_notice: {"Notification", [notification: "idle_prompt"]},
    permission_prompt: {"Notification", [notification: "permission_prompt"]},
    prompt: {"UserPromptSubmit", [from: "tech-lead"]},
    pre_tool_use: {"PreToolUse", [tool: "Bash"]},
    post_tool_use: {"PostToolUse", [tool: "Bash"]},
    subagent_tool: {"PreToolUse", [tool: "Bash", agent_id: "agent-1"]}
  }

  # One hook of the Engineer's session: a refusal of the guard, the end of a turn, an idle notice, a permission dialog,
  # a prompt, a tool call of the main agent, and a tool call of a subagent.
  defp hook,
    do:
      member_of([
        :refusal,
        :stop,
        :idle_notice,
        :permission_prompt,
        :prompt,
        :pre_tool_use,
        :post_tool_use,
        :subagent_tool
      ])

  defp hook_fact(:refusal, seq),
    do: %EngineerHook{
      session: @card,
      hook: "PermissionDenied",
      seq: seq,
      at: DateTime.add(@green, seq),
      tool: "Bash",
      refusal: %Refusal{
        card: @card,
        tool: "Bash",
        command: "npm install left-pad",
        reason: "[Undermining Oversight]"
      }
    }

  defp hook_fact(kind, seq) do
    {name, fields} = Map.fetch!(@hooks, kind)

    struct!(
      EngineerHook,
      [session: @card, hook: name, seq: seq, at: DateTime.add(@green, seq)] ++ fields
    )
  end

  defp refused?(hooks), do: :refusal in hooks

  # True when a hook after the newest refusal moved the Engineer past it: any hook after it but the end of the turn
  # right after it and the idle notices after that end (the words of conductor#512).
  defp moved_past?(hooks) do
    after_refusal =
      hooks |> Enum.reverse() |> Enum.take_while(&(&1 != :refusal)) |> Enum.reverse()

    case after_refusal do
      [] -> false
      [:stop | notices] -> Enum.any?(notices, &(&1 != :idle_notice))
      [_moves | _rest] -> true
    end
  end

  # Unit: a copy of `Known.stuck/2` that keeps the refusal after any hook fails the law
  # NoCardIsStoppedByARefusalTheEngineerMovedPast only (conductor#512).
  @tag :law_mutants
  @tag timeout: 600_000
  test "a copy of the Stops that keeps a refusal fails the law NoCardIsStoppedByARefusalTheEngineerMovedPast only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def stuck(_stuck, _kind), do: nil],
               ~s[def stuck(stuck, _kind), do: stuck],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:no_card_is_stopped_by_a_refusal_the_engineer_moved_past]
  end

  # Runs Clock Facts over `steps`, each a Card state, the seconds since the last Clock Fact, the age of the Engineer's
  # last hook, and whether a Command is in flight. It applies each change to the Stops, and gives them, the oldest
  # first.
  defp run(steps) do
    {stops, _now} = Enum.reduce(steps, {[], @green}, &step/2)
    stops
  end

  # One Clock Fact of the run: the changes of the Card's open Stop, applied to its Stops.
  defp step({state, gap, hook_age, acting?}, {stops, now}) do
    now = DateTime.add(now, gap)
    view = run_view(state, {hook_age, acting?}, last_end(stops), now)
    open = Enum.find(stops, &(&1.ended_at == nil))
    {apply_changes(stops, open, Stops.changes(open, view, now)), now}
  end

  # The view of the Card at `now`: its Engineer's last hook `hook_age` seconds before, a Command in flight or none, and
  # the end of its newest ended Stop.
  defp run_view(state, {hook_age, acting?}, ended, now),
    do:
      @card
      |> StopView.of(known(state, []))
      |> Map.update!(:engineer, &with_jobs(&1, 0, hook_age, now))
      |> Map.put(:acting, if(acting?, do: %{command: "fresh_start", since: now}))
      |> Map.put(:ended_at, ended)

  defp last_end(stops),
    do: for(%{ended_at: %DateTime{} = at} <- stops, do: at) |> Enum.max(DateTime, fn -> nil end)

  defp apply_changes(stops, open, changes) do
    Enum.reduce(changes, stops, fn
      {:end, at, _by}, stops ->
        List.replace_at(stops, Enum.find_index(stops, &(&1 == open)), %{open | ended_at: at})

      {:start, fields}, stops ->
        stops ++ [Map.put(fields, :ended_at, nil)]

      {:text, _text}, stops ->
        stops
    end)
  end

  # The head of the Card whose walk stops at RequiredChecksReported, as `StateKeeper.StopWrites` gives it to the view
  # (`Stops.unreported_head/1`, conductor#531, conductor#533).
  defp unreported_heads(state) do
    case Stops.unreported_head(entry(state)) do
      nil -> %{}
      head -> %{@card => head}
    end
  end

  # True when the wait of a ci-running Stop passed "No CI started after": it starts at or after the time the view
  # gives. The law reads the time, not the words of the Stop, so a change of the words that makes the item quiet fails
  # `Stops.needs_action?/1` here.
  defp past_wait?(%{cause: "ci-running", began_at: at}, %{unreported: %{over: over}}),
    do: DateTime.compare(at, over) != :lt

  # A `logged-out` Stop after a restart of the Engineer that is done: Conductor restarted it once, so the TechLead must
  # act (conductor#564).
  defp past_wait?(%{cause: "logged-out"}, %{acted: %{command: "restart_engineer"}}),
    do: true

  defp past_wait?(_stop, _view), do: false

  # The Engineer of the view with `jobs` background jobs and its last hook `age` seconds before `now`.
  defp with_jobs(engineer, jobs, age, now \\ @now)
  defp with_jobs(nil, _jobs, _age, _now), do: nil

  defp with_jobs(engineer, jobs, age, now),
    do: %{engineer | jobs: jobs, at: DateTime.add(now, -age)}

  # The newest Command of the Card that the Action log wrote (conductor#496): none, or one of the Commands before the
  # three moments of conductor#496 or another Command that moves the Card, with its age in seconds at @now.
  defp acted do
    one_of([
      constant(nil),
      tuple({
        member_of(
          ~w(move_into_build start_engineer restart_engineer update_branch fresh_start move_card)
        ),
        member_of([5, 240, 3600])
      })
    ])
  end

  # The done job of the newest Command `acted` in the job queue, or none: Oban queued it and ran it at its time.
  defp acted_jobs(nil), do: []
  defp acted_jobs({command, age}), do: [done_job(command, "done", "head-1", age)]

  # True when the Card's newest Command ran within the acting budget, 10 minutes.
  defp fresh?({_command, age}), do: age < 600
  defp fresh?(nil), do: false

  # A Card in Build whose Engineer Conductor started within the start budget (conductor#533). Its Engineer sent no
  # hook yet, and the Build queue does not hold it.
  defp just_started?(state, {"start_engineer", age}),
    do:
      age < 300 and open_build?(state) and state.hook in [:none, nil] and
        state.waiting == []

  defp just_started?(_state, _acted), do: false

  # A Card in Build or Review whose pull request's head has no CI status yet.
  defp no_ci_yet?(state),
    do:
      stage(state) in [:build, :review] and not state.closed? and state.head != nil and
        state.ci == nil

  # A Card that has just moved into Build, with no Engineer, no pull request and no place in the Build queue.
  defp just_moved?(state, {"move_into_build", age}),
    do:
      age < 600 and open_build?(state) and state.hook == :none and state.head == nil and
        state.waiting == []

  defp just_moved?(_state, _acted), do: false

  # An open Card in the Build column whose walk stops in Build.
  defp open_build?(state),
    do: state.stage == :build and stage(state) == :build and not state.closed?

  # A Command in flight: none, one queued a minute ago, or one past the acting budget.
  defp acting(nil), do: nil
  defp acting(:fresh), do: %{command: "fresh_start", since: DateTime.add(@now, -60)}
  defp acting(:hangs), do: %{command: "fresh_start", since: DateTime.add(@now, -3600)}

  # Unit: the Lean proofs of the laws of the Stops hold, and a copy of `Known.cause/2` that gives `session-not-ended`
  # before the stop_engineer is done fails the law NoStopContradictsAFinishedCommand only.
  @tag :law_mutants
  @tag timeout: 600_000
  test "a copy of the Stops that breaks one law fails that law only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def cause("session-not-ended", _view), do: nil],
               ~s[def cause("session-not-ended", _view), do: "session-not-ended"],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:no_stop_contradicts_a_finished_command]
  end

  # Unit: a copy of `Known.cause/2` that ends the open Stop of a Card with no Facts fails the law
  # AnUnreadCardKeepsItsOpenStop only (conductor#542).
  @tag :law_mutants
  @tag timeout: 600_000
  test "a copy of the Stops that ends the Stop of an unread Card fails AnUnreadCardKeepsItsOpenStop only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def cause(_cause, %{over: :not_open}), do: :unknown],
               ~s[def cause(_cause, %{over: :not_open}), do: nil],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:an_unread_card_keeps_its_open_stop]
  end

  # Unit: a copy of `Known.cause/2` that gives a Cause of the Card's old Facts while the Card is unread fails the law
  # AnUnreadCardStartsNoStopFromItsFacts only (conductor#600).
  @tag :law_mutants
  @tag timeout: 600_000
  test "a copy of the Stops that reads an old Fact of an unread Card fails AnUnreadCardStartsNoStopFromItsFacts only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def cause(cause, %{unread?: true}) when cause in @of_facts, do: :unknown],
               ~s[def cause("no-reason", %{unread?: true}), do: :unknown],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:an_unread_card_starts_no_stop_from_its_facts]
  end

  # Unit: a copy of `Known.named/2` that keeps no-reason within the acting budget fails the law NoStateFallsToNoReason
  # only (conductor#492).
  @tag :law_mutants
  @tag timeout: 600_000
  test "a copy of the Stops that keeps no-reason fails the law NoStateFallsToNoReason only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def named("no-reason", false), do: nil],
               ~s[def named("no-reason", false), do: "no-reason"],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:no_state_falls_to_no_reason]
  end

  # Unit: a copy of `Known.waits_on/2` that gives a Cause of CI to a Check that is not that Cause's Check fails the law
  # NoStateFallsToNoReason only (conductor#531).
  @tag :law_mutants
  @tag timeout: 600_000
  test "a copy of the Stops whose Cause does not match the Check that stops the walk fails NoStateFallsToNoReason only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def waits_on(CIGreen, _result), do: "ci-failed"],
               ~s[def waits_on(CIGreen, _result), do: "ci-running"],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:no_state_falls_to_no_reason]
  end

  # Unit: a copy of `Known.ender/2` that leaves a ci-running Stop to CI past "No CI started after" fails the law
  # NoStateFallsToNoReason only (conductor#516). conductor#545 deleted `Known.began/2`, the floor of Conductor's start.
  @tag :law_mutants
  @tag timeout: 600_000
  test "a copy of the Stops whose stopped state nobody ends fails NoStateFallsToNoReason only" do
    assert {:error, failed} =
             Laws.verify_broken(
               ~s[def ender("ci-running", false), do: "ci"],
               ~s[def ender("ci-running", _past?), do: "ci"],
               "conductor/core/stops/known.ex"
             )

    assert Map.keys(failed) == [:no_state_falls_to_no_reason]
  end

  # One Card state: its column (`stage`), its pull request's head, CI and the commit of its required checks, whether
  # they reported, whether its branch is behind master, the verdict of the code review of its head, its Engineer, the
  # newest Build queue (`:unknown` before the first one), whether its work is over, and its green CI in Review. The
  # walk of its Facts gives its Stage (`stage/1`, conductor#531).
  defp card_state do
    fixed_map(%{
      stage: member_of([:draft, :build, :review, :done]),
      head: member_of([nil, "head-2"]),
      ci: member_of([nil, "pending", "success", "failure"]),
      checks: member_of([nil, "head-1", "head-2"]),
      reported?: boolean(),
      behind?: boolean(),
      review: member_of([nil, "pass", "stop"]),
      hook: member_of([:none, nil, "Stop", "UserPromptSubmit", "Notification", "StopFailure"]),
      waiting: member_of([:unknown, [], [@card]]),
      closed?: boolean(),
      green?: boolean(),
      read?: boolean()
    })
  end

  # A Card state of conductor#537: an open Card in Review whose head has green CI and a passed code review, read since
  # its Engineer's newest hook, whose Engineer ended its turn.
  defp green_in_review,
    do:
      map(
        card_state(),
        &%{
          &1
          | stage: :review,
            closed?: false,
            head: "head-2",
            ci: "success",
            checks: "head-2",
            reported?: true,
            behind?: false,
            review: "pass",
            hook: "Stop",
            green?: true,
            read?: true
        }
      )

  # A Card state of conductor#516: an open Card in Build whose pull request's head has no CI status, and whose required
  # checks name that head, so "No CI started after" times them.
  defp no_ci_state,
    do:
      map(
        card_state(),
        &%{&1 | stage: :build, closed?: false, head: "head-2", ci: nil, checks: "head-2"}
      )

  # One completed job of a Command that moves a Card, as `StateKeeper.StopTable.done/0` reads it from the job queue
  # (conductor#545): the result text that ObanUniqueJob kept, or none for a job of an older release. The job queue
  # gives no job of a removal of the `Building` label alone, and no job that has still to run.
  defp done_job do
    gen all(
          command <-
            member_of(
              ~w(merge_pull_request stop_engineer start_engineer restart_engineer move_card review_code)
            ),
          result <- member_of(["done", "done: :branch_updated", nil]),
          head <- member_of(["head-1", "head-2"]),
          age <- member_of([5, 240, 3600])
        ) do
      done_job(command, result, head, age)
    end
  end

  defp done_job(command, result, head, age) do
    at = DateTime.add(@now, -age)
    %{card: @card, command: command, head: head, result: result, queued: at, at: at}
  end

  # What the StateKeeper knows at the Clock Fact, as `StateKeeper.StopRecorder` gives it to the view, with the done
  # jobs `jobs` of the Card's Commands, the oldest first (`StateKeeper.StopView.of_jobs/1`), and the time of the newest
  # Engineers Fact `seen_at`.
  defp known(state, jobs, seen_at \\ @now),
    do:
      Map.merge(
        %{
          cards: %{@card => entry(state)},
          engineers: engineers(state),
          engineers_at: seen_at,
          green: if(state.green?, do: %{@card => @green}, else: %{}),
          unreported: unreported_heads(state),
          # "No CI started after": 600 seconds when NO_CI_STARTED_AFTER is not set.
          no_ci_started_after: 600,
          merge_budget: 600,
          errors: %{},
          acting: %{},
          ended: %{},
          waiting: state.waiting,
          queued: queued(state)
        },
        StopView.of_jobs(jobs)
      )

  # The merge queue by Card, as the newest Build queue gives it: none before the first one, and else one that holds the
  # Card at its head, so a green Card behind master has a known place (conductor#600).
  defp queued(%{waiting: :unknown}), do: %{}
  defp queued(_state), do: %{@card => 0}

  # The time of the GitHost Sensor's newest read of the Card (conductor#542): after the Engineer's newest hook (@green),
  # or none since a start.
  defp read_at(%{read?: true}), do: @now
  defp read_at(_state), do: nil

  # The StateKeeper's entry of the Card: its Facts, and the walk of the Facts with its results (conductor#531).
  defp entry(state) do
    facts = facts(state)
    {walk, results} = Lifecycle.walk(@card, facts, %{})
    %{facts: facts, walk: walk, results: results, read_at: read_at(state)}
  end

  # The Stage of the Card, from the walk of its Facts.
  defp stage(state), do: entry(state).walk.stage

  # The Facts of the Card: the Owner's approval of a Card out of Draft (`Approval.approve/1`), a text that breaks no
  # rule, its pull request, its required checks, and the code review of its head.
  defp facts(state) do
    column = %{draft: "Draft", build: "Build", review: "Review", done: "Done"}[state.stage]

    card = %Conductor.Core.Facts.Card{
      card: @card,
      body: "- The Engineer installs the npm package `left-pad`.\n",
      state: if(state.closed?, do: "closed", else: "open")
    }

    %{column: column, card: card, spec: []}
    |> Approval.approve()
    |> put_pull_request(state)
    |> put_required_checks(state)
  end

  # The pull request of a Card with a head, and the code review of that head when one exists.
  defp put_pull_request(facts, %{head: nil}), do: facts

  defp put_pull_request(facts, state) do
    facts = Map.put(facts, :pull_request, pull_request(state))
    if state.review, do: Map.put(facts, :code_review, review(state)), else: facts
  end

  # The required checks of the commit `state.checks`, which reported or not; none when no read of them came. The checks
  # `state.running` still run, and a check `laws` ended `state.ended_age` seconds before @now (conductor#673).
  defp put_required_checks(facts, %{checks: nil}), do: facts

  defp put_required_checks(facts, state) do
    running = Map.get(state, :running, [])
    ended_age = Map.get(state, :ended_age)
    ended = if ended_age, do: ["laws"], else: []

    Map.put(facts, :required_checks, %RequiredChecks{
      card: @card,
      commit: state.checks,
      required: ["ci"] ++ running ++ ended,
      reported: if(state.reported?, do: ["ci"], else: []) ++ running ++ ended,
      running: running,
      ended_at: ended_age && DateTime.to_unix(DateTime.add(@now, -ended_age))
    })
  end

  # One failed CI job of the head, with or without an Owner step in its log (conductor#674).
  defp failed_job do
    gen all(
          name <- member_of(["PR rules / pr-rules", "PR QA / test", "PR QA / laws"]),
          step <-
            member_of([
              nil,
              "OWNER STEP: make review-writes REPO=Dendral-Platform PR=954",
              "OWNER STEP: x"
            ])
        ) do
      %{name: name, owner_step: step}
    end
  end

  # The pull request: the CI result of its head, the newest master when the branch lacks it, and the failed jobs of a
  # red head, as the GitHost Sensor reads them (conductor#674).
  defp pull_request(state),
    do:
      state
      |> red_pull_request()
      |> PullRequest.with_failed_jobs(Map.get(state, :jobs))

  defp red_pull_request(state),
    do: %PullRequest{
      card: @card,
      number: 12,
      head: state.head,
      ci: state.ci,
      ci_commit: state.head,
      behind: if(state.behind?, do: "master-2"),
      merged: false,
      pushed_at: pushed_at(Map.get(state, :pushed_age))
    }

  # The Git host's time of the newest push, `age` seconds before @now (conductor#533); none for no age.
  defp pushed_at(age) when is_integer(age), do: DateTime.to_unix(DateTime.add(@now, -age))
  defp pushed_at(_age), do: nil

  # The third code review of the head: it passed, or it still blocks after its last fix try.
  defp review(state),
    do: %CodeReview{card: @card, commit: state.head, round: 3, verdict: state.review}

  defp engineers(%{hook: :none}), do: %{}

  # A `StopFailure` is a lost login (conductor#564): the Engineer is logged out until its next prompt.
  defp engineers(%{hook: hook}),
    do: %{
      @card => %Engineer{
        card: @card,
        session: "card-conductor-491",
        hook: hook,
        at: @green,
        logged_out: hook == "StopFailure"
      }
    }

  defp open_stop(nil), do: nil
  defp open_stop(cause), do: %{cause: cause, began_at: @green}

  # True when the newest done merge of `runs` merged the head of the Card's pull request: a later merge of an older
  # head is the newest result. A merge that only updated the branch is not done.
  defp merged?(runs, state) do
    merges =
      for %{command: "merge_pull_request", result: result, head: head} <- runs,
          done?(result),
          do: head

    state.head != nil and List.last(merges) == state.head
  end

  # True when the newest done stop_engineer asked the session to end after the newest done start or restart.
  defp ending?(runs) do
    runs
    |> Enum.filter(&done?(&1.result))
    |> Enum.reduce(false, fn
      %{command: "stop_engineer"}, _ending -> true
      %{command: command}, _ending when command in ~w(start_engineer restart_engineer) -> false
      _run, ending -> ending
    end)
  end

  # True for the result text of a done run, and for a job of an older release, which keeps none: Oban completed it.
  defp done?(result), do: result in ["done", nil]

  # True when the required checks of a Card in Build name an older commit than its open pull request's head.
  defp stale?(state),
    do: stage(state) == :build and state.head != nil and state.checks not in [nil, state.head]
end
