Feature: Conductor writes each action that it takes, with its reason, into a log
  As the Owner
  So that I know what Conductor did to each Card and why, with no search by hand
  I want Conductor to write each action and its reason into a log that the Owner and the TechLead read

  Scenario: A move to the next Stage has a reason in the log
    Given a Card in Build
    When Conductor moves the Card to Review
    Then the log has one line for the move, with the Card, the time, the old Stage, the new Stage and the reason

  Scenario: A move back has a reason in the log
    Given a Card in Build whose design review gives blocking findings
    When Conductor moves the Card back to an earlier Stage
    Then the log has one line for the move, and its reason names the blocking findings

  Scenario: Each other action has a reason in the log
    Given a Card
    When Conductor runs any Command on the Card
    Then the log has one line for the Command, with its reason

  Scenario: The Owner and the TechLead read the log of one Card
    Given a Card that Conductor moved two times
    When the Owner or the TechLead reads the log of the Card
    Then each move shows once, in time order, with its reason
