Feature: The Owner approves an Irreversible merge with a grant line
  As the Owner
  So that I approve a merge once, and no CI run or review is spent while it waits for me
  I want Conductor to merge an Irreversible Card after my grant, in its turn

  Scenario: An Irreversible Card waits for the Owner with no update
    Given an Irreversible Card in Review whose code review passed
    When another Card merges and master moves
    Then Conductor does not update the Card's branch, and the Card stays on the Owner's to-do list

  Scenario: The Owner's grant merges the Card
    Given an Irreversible Card in Review whose branch is behind master
    When the Owner grants "merge conductor#546" and the TechLead spends the grant
    Then the merge queue updates the branch once, CI runs once, and Conductor merges the pull request

  Scenario: A red CI after the grant keeps the Card open
    Given the Owner granted the merge of an Irreversible Card
    When CI fails on the updated branch
    Then Conductor does not merge, and the Card goes back to its Engineer as a red CI
