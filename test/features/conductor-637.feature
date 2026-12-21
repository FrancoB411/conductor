Feature: AGENTS.md names the start that exists
  As the Owner
  So that no agent runs a start command that is gone
  I want AGENTS.md to describe the unit conductor and the command conductor

  Scenario: An agent reads how Conductor restarts
    Given card conductor#622 merged
    When an agent reads the section "When the workstation restarts" of AGENTS.md
    Then it names the unit conductor and the commands conductor start, conductor stop and conductor status
    And it names no user unit, no make boot-off and no systemctl --user
