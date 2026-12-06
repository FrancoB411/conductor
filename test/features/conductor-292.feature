Feature: The AI Session Adapter serves every AI session
  As the Owner
  So that the code names what it does
  I want the Adapter of the AI sessions named the AI Session Adapter

  Scenario: No code names the old Adapter
    Given the code, the config, the tests, the guides, AGENTS.md, README.md and the prompts
    When the rename is done
    Then none of them names Conductor.Adapters.Engineer or the Engineer Adapter
    And the decision records in docs/decisions and the recorded Gitea answers in test/cassettes are not searched
