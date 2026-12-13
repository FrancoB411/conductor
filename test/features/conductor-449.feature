# The scenarios of dendral/conductor#449, run by conductor_449_test.exs.
Feature: A path-filtered job is required only when it runs
  As the Owner
  So that a pull request merges when every job that runs on it passes
  I want Conductor to require a job with a paths filter only when the pull request touches those paths

  Scenario: The pull request does not touch the paths
    Given master's workflow "Visual landing" runs on pull_request with paths "test/visual/**"
    And pull request 762 changes only scripts/tunnels.sh and the Makefile
    When Conductor lists the required checks of pull request 762
    Then "Visual landing / visual-landing (pull_request)" is not among them

  Scenario: The pull request touches the paths
    Given master's workflow "Visual landing" runs on pull_request with paths "test/visual/**"
    And pull request 763 changes test/visual/landing.spec.mjs
    When Conductor lists the required checks of pull request 763
    Then "Visual landing / visual-landing (pull_request)" is among them
