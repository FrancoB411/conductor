Feature: The Performance tray loads, then fills by itself
  As the Owner
  So that a Deploy never makes my measures look gone
  I want the tray to say it is loading until its first read, and then fill with no reload

  Scenario: The tray before the first read
    Given Conductor started less than one read ago
    When the Owner opens the Progress page
    Then each chart of the tray shows "reading the last 24 hours" with a quiet animation
    And no chart shows "not measured"
    And "Merged today" shows a loading state, not 0

  Scenario: The first read arrives while the page is open
    Given the Progress page is open and the tray is loading
    When the Measures Sensor's first read reaches the StateKeeper
    Then each chart and "Merged today" fill with no reload

  Scenario: The first read waits for the Clock
    Given Conductor started and no Clock Fact arrived yet
    When the Measures Sensor reads at start
    Then the read is kept and recorded at the first Clock Fact, or the Sensor reads again right after it
    And the tray fills within one minute of the start

  Scenario: A measure with no data
    Given the Measures Sensor read the window
    And a measure has no value in it
    When the Owner opens the Progress page
    Then that chart shows "not measured"
