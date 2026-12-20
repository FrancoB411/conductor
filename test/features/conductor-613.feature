Feature: Valid code reaches production within 10 minutes of its last push
  As the Owner
  So that each Card goes live minutes after its last valid push, and the merge queue stops waiting on slow CI
  I want CI to end its work in about 7 minutes, and the full law cases to run each night on master

  Scenario: A pull request runs at most 200 cases of each law
    Given a law that names 2,000 cases
    When CI runs the job laws on a pull request
    Then StreamData runs 200 cases of that law

  Scenario: The nightly run of master runs the full law cases
    Given a law that names 2,000 cases
    When the nightly schedule starts PR QA on master
    Then StreamData runs 2,000 cases of that law

  Scenario: A red nightly run shows on master
    Given a rare case breaks a law on master
    When the nightly run of the job laws fails
    Then Gitea shows a red status on the newest commit of master
    And the change failure rate of the Reliability tray counts that commit as red

  Scenario: A pull request that changes no input of the broken-copy tests skips them
    Given a pull request that changes no file of the broken-copy inputs
    When CI runs the job laws on it
    Then the job runs the Lean proofs of the real code and the properties, and no broken-copy test

  Scenario: A pull request that changes an input of the broken-copy tests runs them
    Given a pull request that changes lib/conductor/core/stops.ex
    When CI runs the job laws on it
    Then the job runs every broken-copy test

  Scenario: The two browser parts take about the same time
    Given the measured time of each end-to-end test file
    When CI splits the files into the parts 1 and 2
    Then the two parts differ by less than 1 minute
