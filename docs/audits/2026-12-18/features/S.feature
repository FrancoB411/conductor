# Group S of the audit of 2026-12-18: the StateKeeper's own records.
# Evidence paths are relative to conductor master bcfea85b, unless a line says otherwise.
# Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: The StateKeeper reads each record from its home after a restart
  As the Owner
  So that a restart of Conductor changes no Stop and sends no alert again
  I want the StateKeeper to read each record from the GitHost or the job queue, not from a saved copy

  # SM 12:45; lib/conductor/runtime/state_keeper/stop_recorder.ex:44-51, :133
  @S1 @conductor-545
  Scenario: A restart keeps the done Commands of a Card
    Given ObanUniqueJob ran the MergePullRequest Command of Card A
    When the Owner restarts Conductor
    Then the StateKeeper reads the done Command of Card A from the job queue
    And the StateKeeper starts no Stop for Card A

  # SM merge 12:48; lib/conductor/runtime/state_keeper.ex:385-386
  @S3 @conductor-545 @conductor-546
  Scenario: A restart sends no false merge-not-run alert
    Given the GitHost merged the pull request of Card A
    When the Owner restarts Conductor
    Then the StateKeeper starts no merge-not-run Stop for Card A
    And Conductor sends the Owner no Delay message for Card A

  # AC runtime; lib/conductor/runtime/storage/card_state.ex:78
  @S4 @conductor-545 @conductor-546
  Scenario: A restart gives each Card all its Facts
    Given the StateKeeper holds the Facts of Card A
    When the Owner restarts Conductor
    Then the StateKeeper holds the same Facts of Card A after its first Poller pass

  # RS R1; lib/conductor/inputs/poller_pass.ex:67-68
  @S6 @conductor-541
  Scenario: A restart keeps each running Engineer
    Given the Engineer of Card A works on its Card
    When the Owner restarts Conductor
    Then Conductor sends no StopEngineer Command for Card A

  # RS R2; lib/conductor/core/stops.ex:498
  @S7 @conductor-542
  Scenario: A restart keeps each open Stop
    Given Card A has an open ci-failed Stop past its Time budget
    When the Owner restarts Conductor
    Then the StateKeeper keeps the same Stop of Card A open
    And Conductor sends the Owner no second Delay message

  # RS R3; lib/conductor/core/approval.ex:52
  @S8 @conductor-543
  Scenario: A restart reports each changed input once
    Given Conductor wrote on Card A that its Story changed after the Owner approval
    When the Owner restarts Conductor
    Then Conductor writes no second ReportChange comment on Card A

  # RS R4; lib/conductor/core/facts/failed_commits.ex:27
  @S9 @conductor-544
  Scenario: A restart keeps every failed commit of a pull request
    Given CI failed on two commits of the pull request of Card A
    When the Owner restarts Conductor
    Then the FailedCommits Fact of Card A lists both commits

  # AC F4; lib/conductor/runtime/state_keeper/merge_table.ex:122, :142, :161
  @S10 @conductor-537
  Scenario: The merge times come from the GitHost
    Given the GitHost merged the pull request of Card A at 9:30
    When Conductor reads the pull request at 9:40
    Then the StateKeeper records 9:30 as the merge time of Card A

  # AC F4; lib/conductor/runtime/state_keeper/performance_recorder.ex:40
  @S11 @conductor-537
  Scenario: A restart marks no good merge as failed
    Given CI gave a green status on the newest merge commit of master
    When the Owner restarts Conductor
    Then the StateKeeper records no failed Deploy for that merge

  # AC F3; N 11:05 PM EST; lib/conductor/core/to_do_reads.ex:28, :205
  @S12 @conductor-534
  Scenario: A restart keeps the Waits that the TechLead read
    Given the TechLead read the Wait of Card A on its to-do list
    When the Owner restarts Conductor
    Then Conductor does not give the Wait of Card A the Cause not-acknowledged

  # AC F9; lib/conductor/runtime/state_keeper.ex:659
  @S13 @conductor-525
  Scenario: A restart keeps one engineer-waiting Stop
    Given Card A waits in the Build queue with an engineer-waiting Stop
    When the Owner restarts Conductor
    Then the StateKeeper keeps one engineer-waiting Stop for Card A

  # AC F5; lib/conductor/runtime/state_keeper/card_marks.ex:45
  @S14 @conductor-538
  Scenario: Conductor removes the Building label of an ended Engineer
    Given the AI Coding Tool ended the Engineer of Card A while Conductor was down
    When the Owner starts Conductor
    Then Conductor removes the Building label from Card A

  # RS; lib/conductor/inputs/sensors/board.ex:18
  # Workflow 2026-12-19: the TechLead found this claim false; conductor#586 holds the check.
  @S15 @conductor-586
  Scenario: A restart keeps the Stops of a Card in Draft
    Given Card A in Draft has an open blocked Stop
    When the Owner restarts Conductor
    Then the StateKeeper keeps the blocked Stop of Card A open

  # RS; lib/conductor/runtime/state_keeper/stop_recorder.ex:327
  @S16 @conductor-545
  Scenario: The daily clean keeps the Action log of an open Card
    Given the Action log of the open Card A holds an entry of 31 days ago
    When the StateKeeper runs the daily clean after a restart
    Then the Action log of Card A keeps that entry

  # RS; no path given
  @S17 @conductor-586
  Scenario: A restart keeps a request to run a Check again
    Given the TechLead sent run_check_again for the Check CIGreen of Card A
    When the Owner restarts Conductor before Conductor runs the Check
    Then Conductor runs the Check CIGreen of Card A again

  # Fresh scan A5; lib/conductor/runtime/storage/stop.ex:18
  # Workflow 2026-12-19: master already ended its second half; ReportDelay writes no comment on the GitHost.
  @S18 @conductor-591
  Scenario: Each Stop has one home
    When the TechLead reads the module of the stops table
    Then the module names the home of each Stop beside its bound

  # Fresh scan A8; lib/conductor/runtime/storage/session_state.ex:23
  @S20 @conductor-591
  Scenario: A restart trusts no old hook state
    Given the StateKeeper saved "working" for the Engineer of Card A
    And the Engineer of Card A became idle while Conductor was down
    When the Owner restarts Conductor
    Then the StateKeeper shows the Engineer of Card A as unknown until its next hook

# Code/technical: these claims name the shape of the code, and no person sees a harm.
# S2 (AC PATCH; lib/conductor/core/stops.ex:490, :534, :629; conductor#545): conductor#516 patched S1 with known_from floors.
#   Test: an architecture test fails when stops.ex names known_from.
# S5 (SM merge; lib/conductor/core/command_picker.ex:388; conductor#545): the done MergePullRequest job already holds what done.merged holds.
#   Test: an architecture test fails when StopRecorder keeps a done map.
# S19 (fresh scan A6; lib/conductor/runtime/state_keeper.ex:114; conductor#591): the Action log copies the job results of the job queue for 30 days.
#   Test: the module of the actions table names its home beside its bound.
# S21 (fresh scan A12; lib/conductor/runtime/storage/setting.ex; no Card): the settings table saves the derived rows limit_moved_in and limit_change.
#   Test: the module of the settings table names its home beside its bound.
# S22 (fresh scan A14; lib/conductor/runtime/storage/review_score.ex:22; conductor#591): review_scores copies the Score of each review comment.
#   Test: the module of the review_scores table names its home beside its bound.
# S23 (fresh scan A15; lib/conductor/runtime/state_keeper/grants.ex:24; conductor#591): no rule names Conductor as the home of grants and session ends.
#   Test: the module of each table names its home beside its bound.
