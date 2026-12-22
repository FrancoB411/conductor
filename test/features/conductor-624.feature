Feature: Every session holds each skill of dendral/guides at master
  As the Owner
  So that each session follows the newest skill, and nobody keeps a copy by hand
  I want Conductor to copy each skill of dendral/guides into each session at its start

  Scenario: A new Engineer gets each skill
    Given dendral/guides holds the skill user-centered-audit at master
    When Conductor starts the Engineer of a Card
    Then the Card's Linux user holds the file .claude/skills/user-centered-audit/SKILL.md in its home
    And the file matches the file of dendral/guides at master

  Scenario: The TechLead gets a changed skill at its next start
    Given the Owner changed the skill user-centered-audit in dendral/guides
    When Conductor starts the TechLead
    Then the TechLead's skills folder holds the changed text

  Scenario: A removed skill leaves the session
    Given Conductor wrote the skill old-audit into the TechLead's skills folder
    And dendral/guides no longer holds old-audit
    When Conductor starts the TechLead
    Then the skills folder no longer holds old-audit

  Scenario: A skill that Conductor did not write stays
    Given the TechLead's skills folder holds a skill that Conductor did not write
    When Conductor starts the TechLead
    Then that skill stays as it was

  Scenario: The start goes on when the GitHost does not answer
    Given the GitHost does not answer the read of dendral/guides
    When Conductor starts the Engineer of a Card
    Then the Engineer starts with the skills that it held before
    And the server log names the failed read
