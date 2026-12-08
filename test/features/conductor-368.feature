Feature: A merge on master never breaks a running CI
  As an Engineer
  So that CI stays green while another Card merges into master
  I want the diff-cover step to compare with the master that the run read at its start

  Scenario: Master moves while CI runs
    Given CI runs on a pull request
    And the test job read master at its start
    When another pull request merges into master during the run
    Then the diff-cover step compares with the master that the run read at its start
    And the step passes when every changed line is covered
