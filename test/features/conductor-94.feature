Feature: Conductor measures its own performance
  Scenario: Conductor computes the six measures for a week
    Given a week with 3 merged Cards, one revert, and one Stop that the Owner ended after 40 minutes
    When the week's measures run
    Then Conductor saves the lead time, deploy frequency, change failure rate, time to restore and Owner touches per card for that week
    And each measure names its goal, Speed or Reliability
    And no person typed a value

  Scenario: Tokens per card is not measured before card 117 is built
    Given no token counts recorded for any Card
    When the day's measures run
    Then tokens per card shows "not measured", not zero

  Scenario: The TechLead reads the Punch list of Stops
    Given 3 closed Stops of the Cause ci-failed of 10, 20 and 30 minutes, and one open Stop of the Cause owner-decision that began 50 minutes ago
    When the TechLead runs the Punch list Query through the API
    Then ci-failed comes first with 60 minutes, 3 Stops and its 3 longest Cards
    And owner-decision comes next with 50 minutes and 1 Stop

  Scenario: The merge time budget comes from the merge history
    Given 20 merges of reversible pull requests with green CI, and 90 of each 100 merged within 14 minutes of the green CI
    When a reversible pull request stays green and unmerged for 15 minutes
    Then a merge-not-run Stop starts at 14 minutes

  Scenario: The merge time budget is 10 minutes before 20 merges exist
    Given 19 merges of reversible pull requests with green CI
    When a reversible pull request stays green and unmerged for 11 minutes
    Then a merge-not-run Stop starts at 10 minutes

  Scenario: An irreversible pull request with green CI waits on the Owner
    Given a Card with the label change/irreversible whose pull request has green CI
    When nobody merges it
    Then the Cause of its Stop is owner-decision, not merge-not-run

  Scenario: Conductor counts Owner messages per merged Card and Owner moves of reversible Cards
    Given a week with 4 merged reversible Cards, 8 Owner messages about them, 1 Owner move into Build and 0 Owner merges
    When the week's measures run
    Then Owner messages per merged card is 2, with the goal about 2
    And Owner moves of reversible Cards is 1, and Owner merges of reversible Cards is 0, each with the goal 0
    And the API Query of the week returns these numbers, and no person typed a value
