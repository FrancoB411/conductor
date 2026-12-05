Feature: Conductor rolls back a crashed copy
  As the Owner
  So that a bad commit never leaves Conductor down
  I want the old copy to start again when the new copy crashes after the hand-over

  Scenario: The new copy crashes after the hand-over
    Given Blue took the lock from Green on a new commit
    When Blue exits within the watch time
    Then Green starts again on its last good commit, takes the lock, and writes the bad commit to deploy-failed

  Scenario: A bad commit is not tried again
    Given a commit in deploy-failed
    When the working copy reads master at that commit
    Then it starts no Deploy
