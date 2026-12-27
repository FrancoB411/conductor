Feature: A green Card merges without a second CI run when master changed other files
  As the Owner
  So that a finished Card reaches me sooner
  I want Conductor to test master after such a merge, not the branch before it

  Scenario: Master changed other files
    Given a green, reviewed Card whose branch lacks one commit of master
    And that commit shares no code file with the branch
    When it is the Card's turn to merge
    Then Conductor merges the Card with no second CI run
    And the full CI starts on the new master commit

  Scenario: Master changed the same file
    Given a green, reviewed Card whose branch lacks one commit of master
    And that commit changed a code file that the branch also changed
    When it is the Card's turn to merge
    Then Conductor updates the branch, and CI runs before the merge

  Scenario: Master is red
    Given the CI of the newest master commit failed
    When the next green Card waits to merge
    Then Conductor merges no Card without a second CI run
    And the TechLead's to-do list names the failed job and each Card that merged since the last green master

  Scenario: Conductor deploys itself
    Given a master commit whose CI still runs
    When Conductor looks for a new version of itself
    Then it deploys the newest master commit whose CI passed
