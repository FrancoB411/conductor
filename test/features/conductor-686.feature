Feature: The start command says how to open the TechLead
  As a user who just installed Conductor
  So that I reach the TechLead without searching the guides
  I want conductor start and conductor status to end with the attach line, and conductor attach to work in any shell

  Scenario: The user starts Conductor
    Given Conductor is installed with the one-time setup
    When the user runs conductor start
    Then its last line is "Open the TechLead: conductor attach tech-lead"

  Scenario: The user reads the status
    Given Conductor runs
    When the user runs conductor status
    Then its last line is "Open the TechLead: conductor attach tech-lead"

  Scenario: A session that Conductor started
    Given the TechLead's session, which Conductor started
    When it runs conductor attach
    Then the command of scripts/conductor answers with the list of sessions
    And the usage of the Elixir release never shows
