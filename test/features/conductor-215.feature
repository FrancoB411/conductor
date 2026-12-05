Feature: Conductor starts at boot
  As the Owner
  So that a restart of the machine never stops the Cards for long
  I want Conductor to start by itself after a boot

  Scenario: The machine restarts
    Given Conductor ran before the restart
    When the workstation boots
    Then Conductor runs within 5 minutes, holds the Lock and reads the Board

  Scenario: A person runs make start after the boot start
    Given Conductor started at boot
    When the TechLead runs make start
    Then make start names the running copy and starts nothing
