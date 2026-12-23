Feature: The Performance charts come back fast after a Deploy
  As the Owner
  So that a Deploy never makes my measures look gone
  I want the charts to fill within a minute, or to say why they do not

  Scenario: The charts fill after a Deploy on a busy day
    Given 150 merges in the last 7 days and a Git host that answers each call in 300 ms
    When Conductor starts
    Then the first read ends within 30 seconds
    And each chart of the tray fills with no reload

  Scenario: The first read fails
    Given a Git host that does not answer the first read
    When that read ends
    Then the Measures Sensor reads again within 30 seconds, not after 10 minutes

  Scenario: The reads keep failing
    Given two reads of the Measures Sensor in a row failed
    When the Owner looks at the to-do list
    Then the list names the Measures Sensor as unreachable
