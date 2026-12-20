Feature: CI spends Lean time only on a change that can break a law
  As the Owner
  So that a Card merges in minutes, and a busy runner never fails a Card
  I want the broken-copy tests to run only for a change of the core or its laws, and each speed test to count work

  Scenario: A Card that leaves the core alone skips the broken copies
    Given a pull request changes mix.exs and a file under lib/conductor_web
    When PR QA runs
    Then the job laws runs the laws with no broken copy
    And the job law-mutants reports a pass with no test run

  Scenario: A Card that changes the core runs the broken copies
    Given a pull request changes lib/conductor/core/stops.ex
    When PR QA runs
    Then the job law-mutants runs every broken-copy test

  Scenario: The nightly run runs every broken copy
    Given the schedule starts PR QA on master at 08:00 UTC
    When PR QA runs
    Then the job law-mutants runs every broken-copy test

  Scenario: A slow runner does not fail the side-menu test
    Given the runner is busy, and the side-menu slide ends after 520 ms
    When the side-menu test runs
    Then the test passes when the slide has no long task and no layout
