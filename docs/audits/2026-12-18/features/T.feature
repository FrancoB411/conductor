# Group T of the audit of 2026-12-18: the Stops and the to-do list.
# Evidence paths are relative to conductor master bcfea85b, unless a line says otherwise.
# Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: Each Stop names the true wait, and each to-do list shows it
  As the TechLead
  So that each stopped item on my to-do list needs someone
  I want the StateKeeper to give each Card one true Stop, with its true start and its true ender

  # AC F6; lib/conductor/core/stops.ex:612-622; stop_view.ex:287, :361
  @T1 @conductor-531
  Scenario: The Stop names the Check that stops the walk
    Given the branch of Card A is behind master
    And the StateKeeper walks Card A and stops at the Check MasterCurrent
    When the TechLead reads the to-do list
    Then the item of Card A names the Cause of the Check MasterCurrent

  # N 1:15 AM EST, conductor#557; lib/conductor/core/stops.ex:490, :599, :601
  @T2 @conductor-531
  Scenario: A Card that stops at NoConflicts gets a Stop
    Given the StateKeeper walks Card A and stops at the Check NoConflicts
    When the TechLead reads the to-do list
    Then the to-do list shows an item with an open Stop for Card A

  # SM ci-running; AC F14; lib/conductor/runtime/state_keeper/stop_view.ex:292, :321
  @T3 @conductor-527 @conductor-531
  Scenario: A required job that waits on other jobs is no missing CI
    Given the CI runner runs the CI of Card A, and the job "PR QA / e2e" waits on two jobs
    When the TechLead reads the to-do list
    Then the item of Card A says "waiting on CI"
    And no item says "No CI started"

  # AC F2; lib/conductor/runtime/state_keeper/stop_recorder.ex:399, :357, :353
  @T4 @conductor-533
  Scenario: A restart keeps the time of "No CI started"
    Given the Engineer of Card A pushed a commit at 9:00, and the CI runner started no CI
    When the Owner restarts Conductor at 9:20
    Then the Stop of Card A counts its time from 9:00

  # SM owner-decision; lib/conductor/core/stops.ex:622
  @T9 @conductor-542
  Scenario: A new pull request gives no owner-decision Stop
    Given the Engineer of Card A opened its pull request
    When the TechLead reads the to-do list before the GitHost Sensor reads the pull request
    Then the StateKeeper gives Card A no owner-decision Stop

  # SM ci-running, 162 rows, median 17 s; lib/conductor/core/stops.ex:516
  @T10 @conductor-584
  Scenario: A CI bot comment keeps the ci-running Stop
    Given Card A has an open ci-running Stop
    When the CI bot writes a comment on the pull request of Card A
    Then the StateKeeper keeps the same ci-running Stop of Card A open

  # SM ci-running; lib/conductor/core/stops.ex:516
  @T11 @conductor-584
  Scenario: A NotifyEngineer Command in flight keeps the ci-running Stop
    Given Card A has an open ci-running Stop
    When ObanUniqueJob runs a NotifyEngineer Command for Card A
    Then the StateKeeper keeps the same ci-running Stop of Card A open

  # SM owner-decision; no path given
  @T12 @conductor-584
  Scenario: One question dialog gives one Stop
    Given the Engineer of Card A asks the Owner one question in a dialog
    When the AI Coding Tool sends a second permission_prompt hook for the same dialog
    Then the StateKeeper keeps one owner-decision Stop for Card A
    And the Stop keeps its first start time

  # SM owner-decision; lib/conductor/core/stops.ex:325
  @T13 @conductor-584
  Scenario: The Stop names its true ender
    Given Card A has an open ci-running Stop
    When the CI runner ends the CI run of Card A
    Then the StateKeeper records CI, not card-changed, as the ender of the Stop
    And the StateKeeper records the end time of the CI run

  # N 4:26 PM EST; no path given
  @T14 @conductor-534 @conductor-584
  Scenario: An owner-decision Stop of another repo reaches the TechLead's to-do list
    Given Card Dendral-Platform#1 has an open owner-decision Stop
    When the TechLead reads the to-do list
    Then the to-do list shows the item of Card Dendral-Platform#1

  # N 11:55 PM EST; no path given
  @T15 @conductor-534 @conductor-584
  Scenario: A Delay is on the TechLead's to-do list too
    Given Conductor sent the Owner a Delay message for the ci-failed Stop of Card A
    When the TechLead reads the to-do list
    Then the to-do list shows the item of Card A

  # SM merge; app-template#41, stop 3148
  @T16 @conductor-541 @conductor-542
  Scenario: A restart gives no false ci-failed Stop
    Given the Engineer of Card A fixes a red CI result
    When the Owner restarts Conductor
    Then the StateKeeper gives Card A no new ci-failed Stop before it reads the Engineers

  # Fresh scan B4; lib/conductor/core/stops.ex:384; config/config.exs:122-145
  @T18 @conductor-585
  Scenario: A pull-request-unlinked Stop becomes a Delay
    Given Card A has an open pull-request-unlinked Stop
    When the Clock passes the Time budget of the Cause pull-request-unlinked
    Then the StateKeeper saves a Delay for Card A

  # Overnight O; lib/conductor/core/stops.ex:92
  @T19
  Scenario: A green Card behind master waits in the merge queue
    Given CI ended green on Card A, and its branch is behind master
    When the TechLead reads the to-do list before the next Poller pass
    Then the item of Card A has the Cause merge-waiting
    And no item has the Cause conductor-error

  # Overnight O, conductor#569; lib/conductor/core/stops.ex:49, :570
  @T20
  Scenario: The merge-not-run Stop starts after the code review
    Given CI ended green on Card A
    When Conductor runs ReviewCode on Card A
    Then the StateKeeper gives Card A no merge-not-run Stop
    And Conductor sends the Owner no Delay message for Card A

  # Overnight O; T4 names two of the timers
  @T21 @conductor-533
  Scenario: A restart keeps the start time of every open Stop
    Given Card A has an open owner-decision Stop that started at 9:00
    When the Owner restarts Conductor at 9:30
    Then the Stop of Card A counts its time from 9:00
    And Conductor sends the Owner no second Delay message

# Code/technical: these claims name the shape of the code, and no person sees a harm.
# T5 (AC F2; lib/conductor/core/stops.ex:541-548, :552-568; conductor#533): two rules time one start wait.
#   Test: an architecture test fails when two Stop rules give the Cause engineer-not-started.
# T6 (AC F6; lib/conductor/core/stops.ex:477, :584; conductor#536): two timers say "Conductor is late".
#   Test: an architecture test fails when two functions read the acting budget.
# T7 (AC F6; lib/conductor/core/stops.ex:205-207; core/engineer_state.ex:36; conductor#536): Stops and EngineerState each hold a list of hook states.
#   Test: an architecture test fails when stops.ex names a hook name.
# T8 (AC F6; lib/conductor/core/command_results.ex:60; stop_view.ex:139; conductor#536): two readers decide that a Command is done.
#   Test: an architecture test fails when a module other than CommandResults reads a done result.
# T17 (fresh scan B3, B5; lib/conductor/core/stops.ex:126, :147, :172; conductor#585): Stops holds the Cause list four times, and two lists differ.
#   Test: a law test fails when a Cause of the budget keys has no pill words.
