Feature: The code review checks each principle of Conductor's guides that a diff can break
  As the Owner
  So that a diff that breaks a principle of Conductor never merges unseen
  I want each such section to hold a review mark, and no mark on a rule that a build check keeps

  Scenario: A diff breaks a marked principle
    Given a pull request that keeps a Card's Stage in a process field
    When Conductor reviews the pull request
    Then the checklist holds the row "RULE architecture/card-lifecycle.md#2-stages"

  Scenario: A rule that Credo keeps gets no row
    Given a pull request that changes guides/architecture/modules.md
    When Conductor builds the checklist
    Then no row comes from the section of Conductor.Runtime
