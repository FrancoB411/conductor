Feature: CI proves the CommandPicker's laws
  As the Owner
  So that no change makes Conductor merge or move a Card against its rules
  I want each law of the CommandPicker proved in CI for every Event

  @laws
  Scenario: The picker merges only the head of a Card in Review
    Given any CardChanged Event
    When the CommandPicker picks its Commands
    Then it picks merge_pull_request if and only if the stage is review, the fix is merge_pull_request and the fingerprint is a binary, and the Command names the event's head

  @laws
  Scenario: At most three Commands, no two of the same kind
    Given any CardChanged Event
    When the CommandPicker picks
    Then it picks at most three Commands, and no two of the same kind

  @laws
  Scenario: A move carries its column
    Given any Card and any Stage of the four
    When the CommandPicker picks a move_card Command
    Then the Command carries the column of that Stage as its own value, and no module reads the column out of the fingerprint

  Scenario: Each Command name has one home
    Given each Command that the CommandPicker can pick
    When ObanUniqueJob keeps it as a job and reads the job back
    Then ObanUniqueJob runs the Command module of that name, and both modules read the names from one list

  @law_mutants
  Scenario: A broken law fails CI
    Given a change to the CommandPicker that breaks one law
    When CI runs
    Then the laws job fails and names the law
