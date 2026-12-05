Feature: The Progress page shows what each Card does
  Scenario: The Owner sees each active Card and its time in state
    Given two Cards in Build, one working and one waiting on CI for 5 minutes
    When the Owner opens /progress
    Then each Card shows its state and its time in that state

  Scenario: The Owner's to-do list shows only Delays
    Given one Delay and one Wait under budget
    When the Owner opens /progress
    Then the Owner's list shows the Delay only

  Scenario: Conductor counts the burn-down of a group of Cards each day
    Given the Known breaks list of card 138 names 35 Cards, and 2 of them are closed
    When the day's count runs and the Owner opens /progress
    Then the page shows a row with the date, Total 35, Closed 2 and Open 33 next to the roadmap graph
    And no person typed the row

  Scenario: The Owner sees the six Performance measures and their trend
    Given card 94 saved the six Performance measures for each of the last 4 weeks
    When the Owner opens /progress
    Then the page shows each measure, its goal and its trend over the 4 weeks, next to the burn-down
    And tokens per card shows "not measured" until card 117 is built

  Scenario: The Progress page and the public board match their approved designs
    Given the approved designs of the Progress page and the public board, and the story states of their components
    When the visual test opens each page in each data state at 1440 px and 390 px
    Then each picture matches its approved design, and each component matches its story states
