Feature: The Irreversible label holds until the Owner approves the merge
  As the Owner
  So that no change that nobody can undo merges without my word
  I want Conductor to remember that a Card had the label

  Scenario: The label goes off after the move into Build
    Given a Card in Build that the Owner approved with the label "change/irreversible"
    When an account takes the label off and each other Check passes
    Then Conductor does not merge the Card
    And the Card waits on the Owner's line "merge <repo>#<n>"

  Scenario: The label goes off in Draft
    Given a Card in Draft that had the label "change/irreversible"
    When an account takes the label off and the Owner moves the Card into Build
    Then the approval comment says that the Card had the label
    And Conductor waits on the Owner's line "merge <repo>#<n>" before the merge

  Scenario: The Owner approves the merge
    Given a Card that had the label and waits on the Owner
    When the Owner writes "merge <repo>#<n>"
    Then Conductor merges the Card when its checks pass

  Scenario: Conductor restarts
    Given a Card whose label went off while Conductor was stopped
    When Conductor starts and reads the Card
    Then the Card still waits on the Owner

  Scenario: A Card never had the label
    Given a Card with no "change/irreversible" label in its history
    When its checks pass
    Then Conductor merges it with no question, as today
