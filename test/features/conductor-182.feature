Feature: The Progress page shows what each Card does
  Scenario: The Owner sees each active Card and its time in state
    Given two Cards in Build, one working and one waiting on CI for 5 minutes
    When the Owner opens /progress
    Then each Card shows its state and its time

  Scenario: The Owner's to-do list shows only Delays
    Given one Delay and one Wait under budget
    When the Owner opens /progress
    Then the Owner's list shows the Delay only

  Scenario: The Owner sees the Performance measures and their trend
    Given the merges of today, read by the Measures Sensor at 10:30 AM
    When the Owner opens /progress
    Then the page shows each of the nine measures, its goal and its line over the last 24 hours
    And a measure with no data shows "not measured"

  @e2e
  Scenario: The Progress page matches its approved design
    Given the approved design of the Progress page, and the story states of its components
    When the visual test opens the page in each data state at 1440 px and 390 px
    Then each picture matches its approved design, and each component matches its story states

  Scenario: Conductor writes no state label
    Given a Card that stops on CI and then goes on
    When Conductor handles the Stop
    Then the Card on the Board gets no Now: label and no Delay label
    And the Delay sends no email to the Owner, as CI ends its Stop
