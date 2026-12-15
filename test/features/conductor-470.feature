Feature: A Check that waits shows as pending on the commit
  As Franco
  So that no Card loses a red-check try, or an Engineer's turn, while CI waits for a runner
  I want Conductor to post a waiting Check as pending, never as failure

  Scenario: CI waits in the queue
    Given a pull request whose CI runs are queued
    When Conductor posts its Checks on the head commit
    Then conductor/CIEnded is pending on that commit

  Scenario: CI ends
    Given CI ended green or red on the head commit
    When Conductor posts its Checks
    Then conductor/CIEnded is success

  Scenario: Conductor's own statuses never make CI red
    Given a commit whose only red status is a conductor/ status
    When Conductor reads the CI state of the commit
    Then the CI state comes from the CI jobs only
