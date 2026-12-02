Feature: One policy says what the TechLead and an Engineer may run, where a refused command goes, and how the Owner overrides it
  As the owner
  So that a session uses the right tool the first time, the rules of what a session may do live in one place, and I can lift one refusal in plain words when I need to
  I want the guide to define the tool policy and the Owner's override once

  Scenario: The guide defines the tool policy
    Given the conductor repo after this card
    When a reader opens guides/architecture/tool-policy.md
    Then it says that a refused command is a rule of the Authorizer policy for the TechLead or the Engineer Role, that each rule names the tool that replaces the command and a one-line redirect, how the AI Coding Tool adapter turns the policy into the tool's settings and hook, and what the hook sends to Conductor

  Scenario: The guide defines the Owner's override
    Given the conductor repo after this card
    When a reader opens guides/architecture/tool-policy.md
    Then it says how the Owner grants an override in text, what one grant covers, when it ends, and where Conductor records it

  Scenario: The decision is recorded
    Given the conductor repo after this card
    When a reader opens docs/decisions/
    Then one record says why the tool policy and its override are part of the Authorizer policy, with the alternatives it weighed
