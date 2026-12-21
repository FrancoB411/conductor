Feature: "No CI started" means CI stopped
  As the TechLead
  So that each item on my to-do list needs me
  I want a required check that waits its turn in a running CI run to give no "No CI started" item

  Scenario: The e2e job waits behind the other jobs of a running run
    Given a pull request whose newest commit was pushed 15 minutes ago
    And its required checks laws and suite still run, and its required check e2e has no status
    When Conductor walks the Card
    Then the Card has a ci-running Stop that CI ends
    And its text does not say "No CI started"

  Scenario: CI really stopped
    Given a pull request whose newest commit was pushed 15 minutes ago
    And no required check of the commit has a status
    When Conductor walks the Card
    Then the Stop says "No CI started on commit" and names each required check
    And the TechLead ends the Stop

  Scenario: One check never starts after the others end
    Given every other required check of the newest commit ended 15 minutes ago
    And the required check e2e has no status
    When Conductor walks the Card
    Then the Stop says "No CI started on commit" and names e2e
