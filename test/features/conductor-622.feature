Feature: The Owner starts and stops all of Conductor with one command
  As the Owner
  So that a reboot or a stray script never stops my Engineers for hours
  I want one command that starts Conductor as its own user and repairs its root setup at each start

  Scenario: The workstation boots and every session comes back
    Given Conductor ran the TechLead and one Engineer before a reboot
    When systemd starts the service conductor at boot
    Then Conductor starts the TechLead
    And the TechLead restarts the Engineer of the Card

  Scenario: The start installs a missing sudo rule
    Given a script deleted the sudo rule of the Card users
    When the Owner runs conductor start
    Then the root step installs the sudo rule again
    And Conductor starts the Engineer of a Card in Build

  Scenario: The start refuses with no program of the AI Coding Tool
    Given the setting AI_TOOL_PROGRAM names a file that does not exist
    When the Owner runs conductor start
    Then the start stops and names the setting and the missing program

  Scenario: The Owner stops Conductor and the Engineers keep working
    Given Conductor runs with two Engineers
    When the Owner runs conductor stop
    Then Conductor stops
    And the sessions of the two Engineers keep running

  Scenario: The Owner reads which copy works
    Given Conductor runs on the copy Blue
    When the Owner runs conductor status
    Then the command names the copy, its commit and the state of the service
