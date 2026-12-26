Feature: CI checks the same inputs once
  As the Owner
  So that CI places go to code that nobody checked yet
  I want a CI job to end at once when its exact inputs already passed

  Scenario: A push changes only text
    Given a pull request whose jobs all passed
    When the Engineer pushes a commit that changes only a guide
    Then each job with the same inputs passes within 1 minute
    And its log names the run that passed before

  Scenario: One input changes
    Given a green run of the job "law-mutants"
    When the Engineer pushes a change of one of its inputs
    Then the job runs all its tests

  Scenario: The earlier run was red
    Given a red run of a job
    When the Engineer pushes a commit that changes only a guide
    Then the job runs all its tests

  Scenario: The nightly run
    Given a commit whose jobs all passed in the day
    When the nightly run starts
    Then each job runs all its tests
