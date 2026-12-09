Feature: Conductor runs from its own settings
  As the Owner
  So that Conductor can go open source and move to Coolify by moving one file
  I want every setting of Conductor named in .env.example and read from the environment

  Scenario: No Owner is set
    Given CONDUCTOR_OWNER is not set
    When Conductor starts
    Then it does not start
    And its error names CONDUCTOR_OWNER

  Scenario: A fresh start from .env
    Given a .env made from .env.example with every value filled in
    And no harness settings file and no harness token names
    When the Owner runs make start
    Then Conductor starts and reads the Board

  Scenario: A stranger runs Conductor from the start guide in under ten minutes
    Given a fresh machine with only git and Nix, and no Dendral setup
    And a .env made from .env.example with a Gitea URL, a token and an Owner account
    When the stranger follows guides/start.md, which names one command to start Conductor
    Then Conductor starts and reads the Board
    And less than ten minutes pass from the clone to the first Board read
    And the README and the start guide name no Dendral host, no Owner name and no harness file
