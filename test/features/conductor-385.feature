Feature: The coverage step works on a branch behind master
  As an Engineer
  So that CI gives a real coverage result on each pull request
  I want the coverage step to compare with the merge base of master and the branch

  Scenario: A pull request whose branch is behind master
    Given a pull request whose branch does not hold the newest master commit
    When CI runs the test job
    Then the coverage step compares with the merge base of master and the branch
    And it reports the coverage of the changed lines, not "no merge base"
