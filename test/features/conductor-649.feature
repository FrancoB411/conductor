Feature: A restart changes no stopped state and sends no alert again
  As the Owner
  So that each Deploy and each crash leave every Card's state and every alert as they were
  I want Conductor to decide nothing from a Fact that no Sensor read since the Card's newest start, write or read

  Scenario: A Deploy keeps an open Stop
    Given Dendral-Platform#832 has an open blocked Stop
    When Conductor deploys and the new copy takes the lock
    Then the Stop keeps its id and its start time, and no alert goes out

  Scenario: An Engineer's token works through a Deploy
    Given the Engineer of a Card in Build calls a conductor tool
    And the new copy has not read the Board yet
    When the call reaches the API
    Then the API answers "retry", not "ended", and the call works after the first Board read

  Scenario: A cleared blocker starts no false error
    Given the blocker of a Card merged, and the Card's newest done Command is 8 hours old
    When the Clock Fact comes 1 minute later
    Then no conductor-error Stop starts

  Scenario: A restart of the Engineer ends a stale error
    Given a conductor-error Stop from a tell_engineer that failed with not_running
    When restart_engineer is done and the Engineer pushes a commit
    Then the conductor-error Stop ends

  Scenario: A restarted Engineer is not "did not start" before its first hook
    Given restart_engineer is done for a Card
    And the API has refused no hook of it
    When 5 minutes pass with no hook because the new copy has not read the Card yet
    Then no engineer-not-started Stop starts
