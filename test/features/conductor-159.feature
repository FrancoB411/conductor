Feature: Conductor runs on a repo that is not Conductor, with an AI Coding Tool that is not Claude Code
  As the Owner
  So that a stranger sees proof that Conductor is agent-agnostic and serves more than itself
  I want a Hermes Agent Engineer to take a Card of another repo to merged with no move of mine

  Scenario: The Hermes Agent Adapter takes a Card of another repo to merged
    Given the Hermes Agent Adapter for the Engineer
    And one reversible Card of dendral/bracewater on the Conductor Board
    When the Card moves into Build
    Then a Hermes Agent Engineer builds it, its checks pass, and Conductor merges its pull request
    And the Owner makes no move and no merge for that Card
