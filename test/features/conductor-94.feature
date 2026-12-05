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
