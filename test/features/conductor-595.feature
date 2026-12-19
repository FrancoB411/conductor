Feature: Each session starts with the guides that tell it how to write
  As the Owner
  So that each writer writes my intention in our words, and fewer bugs get past my review
  I want each session to get the guides on writing at each start and after each /clear

  Scenario: The TechLead gets the guides after a /clear
    Given the Owner types /clear in the TechLead's session
    When Conductor gives the TechLead its start text
    Then the start text holds the communication style guide
    And the start text holds the rules of the ubiquitous language
    And the start text holds the section "Know the Why First"
    And the start text links Conductor's term list

  Scenario: The TechLead gets the guides after an auto compaction
    Given Claude Code compacts the TechLead's context on its own
    When Claude Code sends the SessionStart hook with the source "compact"
    Then Conductor gives the TechLead the same start text as after a /clear

  Scenario: The start text stays under the hook limit
    Given the guides at master of dendral/guides
    When Conductor makes the start text of the TechLead
    Then the start text has fewer than 9,500 characters
    And the start text holds the three guide parts

  Scenario: A subagent gets the same guides
    Given the TechLead starts a subagent
    When Conductor gives the subagent its start text
    Then the start text holds the three guide parts

  Scenario: Gitea does not answer
    Given the GitHost gives no answer for a guide
    When Conductor makes the start text of the TechLead
    Then the start text names each of the three guide files to read
