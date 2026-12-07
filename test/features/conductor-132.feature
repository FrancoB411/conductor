Feature: The front door gives Conductor one fixed address
  As the Owner
  So that every caller reaches the working copy of Conductor at one address
  I want port 4010 to lead to the copy that holds the lock

  Scenario: The front door leads to the working copy
    Given Green holds the lock and Blue has stopped
    When a caller sends a request to port 4010
    Then Green answers it

  Scenario: The status command names the working copy
    Given Blue holds the lock
    When the Owner runs the status command
    Then it names Blue, its port and its commit
