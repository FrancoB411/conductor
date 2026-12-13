Feature: The dependency graph of the roadmap milestone

  Background:
    Given the roadmap milestone "Release 2" has 7 Cards, 2 closed and 5 open
    And conductor#431 and conductor#432 wait on conductor#430
    And conductor#433 waits on conductor#431

  @e2e
  Scenario: The tray fits a phone screen
    Given an Engineer works on conductor#431
    When the Owner opens the Progress page at 390 px wide
    Then the tray of conductor#431 draws conductor#430, which conductor#431 waits on, and conductor#433, which waits on conductor#431
    And each line is made of horizontal and vertical segments only
    And the tray is no wider than the screen
    And the tray's progress bar reads "2 of 7 closed"
    And the link "Release 2" opens the milestone page in the GitHost

  Scenario: The Lane cards stack
    Given Engineers work on conductor#430, conductor#431 and conductor#432, and conductor#432 is stopped
    When the Owner opens the Progress page
    Then the three Lane cards overlap, and each shows its Card number and its status
    And only the top Lane card shows its title and description

  Scenario: A click brings a Lane card to the top with its graph
    Given the Lane cards of conductor#430 and conductor#431 are stacked, conductor#430 on top
    When the Owner clicks the header strip of conductor#431
    Then the Lane card of conductor#431 is on top and shows its details
    And the graph under the stack shows conductor#430, which conductor#431 waits on, and conductor#433, which waits on conductor#431

  Scenario: No open Card
    Given every Card of the milestone "Release 2" is closed
    When the Owner opens the Progress page
    Then the page shows the empty state of the approved design
