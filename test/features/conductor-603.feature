Feature: The Progress page stays live under any rate of Events
  As the Owner
  So that I can watch Conductor work at any load
  I want the Progress page to show its data fast and to stay live while Events arrive

  Scenario: The Owner opens the Progress page
    Given the StateKeeper takes 10 seconds for each read
    When the Owner opens the Progress page
    Then the page shows its frame within 1 second
    And the page shows the data when the load ends

  Scenario: A burst of Events arrives during a load
    Given the Progress page loads its data
    When the EventBus sends 50 Events during that load
    Then the page starts one more load after the first load ends
    And the page starts no other load

  Scenario: The Owner presses a Lane card during a load
    Given the Progress page loads its data
    When the Owner presses a Lane card
    Then the page puts that Card on top at once

  Scenario: A load fails
    Given the StateKeeper does not answer a read
    When the Progress page loads its data
    Then the page keeps the data that it read last, and it shows the error notice

  Scenario: The Controls page gets a burst of Events
    Given the Controls page reads its data
    When the EventBus sends 50 Events during that read
    Then the page starts one more read after the first read ends
