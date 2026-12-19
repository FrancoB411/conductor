Feature: One green branch at a time in each repo merges
  As the Owner
  So that each merge to master runs CI again on one Card only, not on each green Card
  I want Conductor to update and test only the next green branch to merge in each repo

  Scenario: Two green Cards fall behind master
    Given Cards A and B of one repo, both with green CI, A above B in the Build column
    When another Card merges to master
    Then Conductor runs update_branch on A only
    And B gets no update and no new CI run

  Scenario: The next Card merges
    Given Conductor updated A, and B waits behind it
    When A merges to master
    Then Conductor runs update_branch on B within one Poller pass

  Scenario: The Card in its turn fails
    Given Conductor updated A, and B waits behind it
    When CI fails on A's new commit
    Then A goes to its Engineer, and Conductor runs update_branch on B

  Scenario: Two repos
    Given a green Card behind master in conductor and one in Dendral-Platform
    When the queue picks the next Cards
    Then each repo gets one update_branch

  Scenario: A waiting Card shows its place
    Given B waits behind A and one other Card of its repo
    When a Clock Fact comes
    Then B's state pill shows "Queued", its Stop text says "2 ahead in the queue", and it is no Delay
