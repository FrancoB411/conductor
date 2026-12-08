Feature: Conductor keeps a pull request current with master, and the Engineer gets no red CI for it
  As the Owner
  So that a pull request merges only on the newest master, with CI of its newest commit
  I want Conductor's MasterCurrent Check to update a branch behind master, and no CI check to fail for it

  Scenario: Master moves under an open pull request
    Given a Card in Build whose pull request is green
    When another Card merges into master
    Then Conductor updates the branch of the pull request from master
    And no CI check fails because the branch was behind master
    And Conductor tells the Engineer nothing about it

  Scenario: An old result never counts
    Given a pull request whose branch Conductor updated from master
    When CI has not reported on the new commit yet
    Then the Card does not reach Review and does not merge
    Given a pull request on which a Check failed on its old commit
    When the branch gets a new commit
    Then the Conductor runs that Check again on the new commit
    And the old failed result does not hold the Card
