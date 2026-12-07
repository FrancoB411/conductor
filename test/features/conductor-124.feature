# The scenarios of dendral/conductor#124, run by conductor_124_test.exs.
Feature: The CI and lint tools check what they skip today
  As the Owner
  So that each check of CI guards what it says it guards
  I want the Secret Scan, Credo and the migrate check to close their known gaps

  Scenario: A changed gitleaks download fails the Secret Scan
    Given a gitleaks download whose checksum is not the published one
    When CI runs the Secret Scan
    Then the Secret Scan fails before it runs gitleaks

  Scenario: Credo names a nested module called in full
    Given code that calls a nested module in full many times
    When CI runs Credo
    Then Credo names the call

  Scenario: The migrate check reads an ENTRYPOINT script
    Given an app with migrations whose Dockerfile ENTRYPOINT script runs bin/migrate and then the server
    When CI runs the migrate check
    Then the check passes
