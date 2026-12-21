Feature: The Owner opens a Conductor session from any shell
  As the Owner
  So that I can watch the TechLead after a reboot without a tmux version error
  I want conductor attach to use the tmux that Conductor uses

  Scenario: The Owner lists the sessions
    Given Conductor runs and the TechLead session runs
    And the tmux on the Owner's PATH is another version than Conductor's
    When the Owner runs conductor attach as the Conductor user
    Then it lists the sessions, tech-lead among them

  Scenario: The Owner opens the TechLead
    Given the TechLead session runs
    When the Owner runs conductor attach tech-lead as the Conductor user
    Then the TechLead session opens

  Scenario: No session of that name
    Given no session named nope runs
    When the Owner runs conductor attach nope
    Then it fails with an error that names the sessions that run
