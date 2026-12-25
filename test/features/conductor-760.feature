Feature: Only Conductor writes Conductor's words
  As the Owner
  So that no session approves its own work
  I want Conductor to trust only the comments that it signed

  Scenario: Conductor reads its own approval
    Given Conductor wrote and signed the approval of a Card
    When Conductor restarts and reads the Card
    Then the approval counts

  Scenario: A session writes a merge approval
    Given an Irreversible Card that waits on the Owner
    When the shared account writes a comment with the marker of a merge approval and no valid signature
    Then the Card still waits on the Owner
    And the TechLead's to-do list names the comment that Conductor did not write

  Scenario: A session writes a passed code review
    Given a commit with no code review
    When the shared account writes a comment with the marker of a passed review and no valid signature
    Then Conductor reviews the commit itself

  Scenario: A session copies or edits a signed comment
    Given a signed approval comment on one Card
    When the shared account copies it to another Card, or changes one field of it
    Then the copy and the changed comment count for nothing

  Scenario: A Card has comments from before this change
    Given a Card in Build with an approval comment that holds no signature
    When the new version of Conductor starts
    Then Conductor starts no wave of new reviews and asks no approval again for a reversible Card
