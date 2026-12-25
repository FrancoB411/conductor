Feature: Capacity budgets warn before a failure
  As the Owner
  So that no machine runs out of memory or disk before the TechLead brings me a solution
  I want Conductor to read each capacity signal against its budget and warn the TechLead at 80%

  Scenario: The server's memory nears its budget
    Given the budget of the server's used memory is 85%
    And the store of card conductor#668 shows the server at 70% used
    When the Capacity Sensor reads the store
    Then the TechLead's to-do list holds one item "dendral-server memory at 70% of 85% (82% of budget)"
    And the Owner's list holds no item for it

  Scenario: A trend crosses the budget
    Given the server's disk was 40% used 24 hours ago and is 66% used now, under 80% of its budget of 85%
    When the Capacity Sensor reads the store
    Then the TechLead's list holds an item that says the disk reaches 85% in about 18 hours

  Scenario: A signal passes its budget
    Given the server's swap is 80% used and its budget is 50%
    When the Capacity Sensor reads the store
    Then the Owner's list holds one item for it, and Conductor sends the Owner one message for it
    And a second read with the same value sends no second message

  Scenario: The signal falls back
    Given a warning item for the server's memory
    When a read shows the memory under 75% of its budget and no trend that crosses it
    Then the item leaves the TechLead's list

  Scenario: The store does not answer
    Given the store does not answer two reads in a row
    When the Capacity Sensor reads it again and fails
    Then the Owner's list holds the item "the Capacity Sensor cannot read", as for any Sensor
