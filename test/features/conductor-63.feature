Feature: Conductor's tests drive a Card through a stateful Gitea twin
  As the Owner
  So that a change that breaks a real Gitea flow fails CI before it merges
  I want each test to run the real Gitea Adapter against its own stateful Gitea twin

  Scenario: The twin keeps state between calls
    Given a Gitea twin seeded with one Card in Draft
    When the Gitea Adapter adds a label to the Card and then reads the Card
    Then the Gitea Adapter reads the new label

  Scenario: A Card walks from Draft to Done with no real Gitea
    Given a Gitea twin seeded with one Card and its pull request
    When the walking-skeleton scenario runs with the real Gitea Adapter
    Then the twin holds the Card in Done and its pull request merged

  Scenario: The twin answers the same as the real Gitea
    Given each recorded real Gitea answer in test/cassettes
    When the Gitea Adapter sends the same request to a seeded twin
    Then the twin's answer has the same fields the Gitea Adapter reads

  Scenario: Two tests do not share a twin
    Given two scenario tests that run at the same time
    When each changes its own Card
    Then neither test sees the other test's change
