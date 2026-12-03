Feature: A cancelled CI run is not red CI
  As the Owner
  So that an Engineer gets a red-CI message only when a check really failed
  I want Conductor to read a cancelled run as no result, not as a failure

  Scenario: A newer run cancels an older one
    Given a commit whose older CI run was cancelled and whose newer run is in progress
    When the GitHost Sensor reads the pull request
    Then the Card's CI is pending, and Conductor tells the Engineer nothing

  Scenario: A real failure
    Given a commit with a check that failed
    When the GitHost Sensor reads the pull request
    Then the Card's CI is red, and Conductor tells the Engineer once
