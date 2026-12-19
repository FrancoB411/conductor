# Group C of the audit of 2026-12-18: the CommandPicker, the Commands and the job queue.
# Evidence paths are relative to conductor master bcfea85b, unless a line says otherwise.
# Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: The CommandPicker gives each job one path
  As the Owner
  So that each green Card merges and no job runs twice or never
  I want the CommandPicker to pick each Command once for each input, from the Facts

  # N 1:15 AM EST, conductor#557; lib/conductor/core/lifecycle.ex:227-228
  @C1 @conductor-574
  Scenario: A new master commit gives a new branch update
    Given ObanUniqueJob ran UpdateBranch for the head commit of Card A
    And the GitHost merged a new commit into master
    When the StateKeeper walks Card A and stops at the Check MasterCurrent
    Then ObanUniqueJob runs UpdateBranch for Card A again

  # AC F8; lib/conductor/commands/start_engineer.ex:41, :60
  @C2 @conductor-526
  Scenario: The Engineer starts from the Card text that the Checks passed
    Given the Check SpecValid passed on the Card text of Card A
    When StartEngineer starts the Engineer of Card A
    Then the first prompt of the Engineer holds that Card text

  # CI 15:00; no path given
  @C6 @conductor-548
  Scenario: A merge updates one green branch in each repo
    Given the green branches of Cards A and B are behind master
    When the GitHost merges a pull request into master
    Then Conductor updates only the branch of the top Card of the merge queue

  # SM merge; Dendral-Platform#842, 30 minutes
  @C7 @conductor-586
  Scenario: A restart frees a running job
    Given ObanUniqueJob runs ReviewCode for Card A
    When the Owner restarts Conductor
    Then ObanUniqueJob runs ReviewCode for Card A again within 5 minutes

  # CI 15:10, the gaps of conductor#548; no path given
  @C8 @conductor-548
  Scenario: A Card that waits on the Owner gives its merge turn to the next Card
    Given Card A is the top Card of the merge queue, and it has an owner-decision Stop
    When CI ends green on Card B in the same repo
    Then Conductor updates the branch of Card B

# Code/technical: these claims name the shape of the code, and no person sees a harm.
# C3 (AC F9; lib/conductor/runtime/state_keeper/stop_table.ex:26; conductor#525): StopTable holds its own list of the Commands that move a Card.
#   Test: an architecture test fails when StopTable names a Command module.
# C4 (AC F9; lib/conductor/core/events.ex:111-121; conductor#525): Events holds its own copy of the column order.
#   Test: an architecture test fails when events.ex names a column.
# C5 (AC F9; lib/conductor/core/approval.ex:28; conductor#560): Approval holds its own list of moved columns.
#   Test: an architecture test fails when MovedIntoBuild names a column.
# C9 (fresh scan B1; lib/conductor/inputs/sensors/board.ex:18 and four more; conductor#587): six modules hand-write the columns ["Build", "Review"].
#   Test: an architecture test fails when a module outside the CommandPicker names a column string.
# C10 (fresh scan B2; lib/conductor/inputs/sensors/git_host/dependency_reader.ex:42; core/reasons.ex:179; conductor#587): DependencyReader and Reasons write their own column lists.
#   Test: the same architecture test as C9.
# C11 (fresh scan B6; lib/conductor/core/command_picker.ex:154; conductor#574 in part): the CommandPicker hand-builds about 30 fingerprint strings.
#   Test: an architecture test fails when command_picker.ex builds a fingerprint string.
# C12 (fresh scan B7; lib/conductor/core/command_results.ex:52; inputs/sensors/board.ex:84; conductor#587): CommandResults and the Board Sensor both write the Column Fact.
#   Workflow 2026-12-19: kept by design; conductor#491 decided that a Command result writes the Column Fact. No test.
# C13 (fresh scan B10; lib/conductor/core/stops.ex:192; conductor#585): Stops @pills maps Stages to columns a second time.
#   Workflow 2026-12-19: the claim is false; {:draft, "Draft", ...} is the word on a status pill. No test.
