# The scenarios of dendral/conductor#376, run by conductor_376_test.exs.
Feature: The whole history is free of secrets
  As the Owner
  So that the repo is safe to mirror to GitHub
  I want CI to scan every commit of the repo for secrets

  Scenario: CI scans every commit
    Given the repo with its whole history
    When CI runs the full Secret Scan
    Then gitleaks reads every commit of every branch
    And the scan passes only when no commit holds a secret
