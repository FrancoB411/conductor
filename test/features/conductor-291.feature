Feature: Conductor starts and restarts the TechLead
  As the Owner
  So that a TechLead runs wherever Conductor runs, with no harness
  I want Conductor to start the TechLead with the same tools as an Engineer, and restart it from its hand-off

  Scenario: Conductor starts the TechLead when none runs
    Given Conductor runs, the config names an AI Coding Tool, and no tech-lead session runs
    When Conductor checks its sessions
    Then it starts the tech-lead session on that tool
    And its first prompt names the newest hand-off

  Scenario: The TechLead restarts from its hand-off
    Given the tech-lead session runs
    When the TechLead sends restart_tech_lead with the path of a new hand-off
    Then Conductor ends the session and starts it again
    And its first prompt names that hand-off

  Scenario: The TechLead runs on the tool of the config
    Given the config names a second AI Coding Tool for the TechLead
    When Conductor starts the TechLead
    Then the tech-lead session runs on that tool

  Scenario: A restart of Conductor leaves the TechLead running
    Given the tech-lead session runs
    When Conductor restarts
    Then the same tech-lead session still runs, and Conductor starts no second one

  Scenario: TECH_LEAD=off starts no TechLead
    Given TECH_LEAD is off and no tech-lead session runs
    When Conductor checks its sessions
    Then it starts no tech-lead session

  Scenario: A new install's TechLead introduces itself
    Given a new install with no hand-off
    When Conductor starts the TechLead
    Then its first prompt asks it to introduce itself to the Owner
    And the session has Remote Control under the name tech-lead
