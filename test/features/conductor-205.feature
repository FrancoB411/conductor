Feature: Each Sensor reads on its own
  As the Owner
  So that one slow outside tool never stops the time or the other Facts
  I want each Sensor on its own loop, and a failing Sensor shown as unreachable

  Scenario: A slow Gitea read does not hold the Clock
    Given a GitHost read that takes longer than its time limit
    When the Poller runs
    Then the read stops with a timeout Fact, and the Clock and the Engineers Sensor send their Facts on time

  Scenario: Two failed reads make a Sensor unreachable
    Given the Board Sensor fails two reads in a row
    When the second read fails
    Then the StateKeeper records the Board Sensor as unreachable, and the Owner sees it in the to-do list
