Feature: Each Progress chart names a cause
  As the Owner
  So that each chart tells me what to fix, not only that a number is high
  I want the CI wait and the lead time split into parts, Delays that wait on me, and a change failure rate that sees failures

  Scenario: Many CI rounds
    Given a merged Card had 5 CI rounds of 4 minutes each
    When the tray shows the CI charts
    Then "CI rounds per Card" shows 5 against its budget of 3
    And "Minutes per CI round" shows 4

  Scenario: A Card waits for an Engineer
    Given a Card waited 3 hours in the Build queue and its Engineer worked 2 hours to the merge
    When the tray shows the lead time charts
    Then "Wait for an Engineer" shows 3 hours and "Build to merge" shows 2 hours

  Scenario: Delays that wait on the Owner
    Given one Delay of a Stop that the Owner ends and three Delays of Stops that CI ends
    When the tray counts Delays
    Then the Delays chart shows 1

  Scenario: A failed Deploy after a merge
    Given a merge, and a Deploy of its commit that failed its smoke test
    When the tray counts the change failure rate
    Then that merge counts as one failed change

  Scenario: A RollBack
    Given a merge, and a RollBack of its copy within 300 seconds of the hand-over
    When the tray counts the change failure rate
    Then that merge counts as one failed change
