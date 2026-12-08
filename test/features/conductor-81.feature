Feature: Each AI session gets its context at each start, restart, clear and compaction
  As the Owner
  So that each session communicates by the guide, knows its tools and works on its task with no correction from me
  I want each session given the communication guide, its tools and its task each time it starts or loses its context

  Scenario: The TechLead gets its hand-off after a /clear
    Given a hand-off folder with three hand-offs
    When the SessionStart hook of the TechLead runs with the source clear
    Then the text names the newest hand-off of the folder, the communication style guide, and the line "Call to_do first"

  Scenario: An Engineer gets its Card after a /clear or a compaction
    Given an Engineer of a Card in Build
    When the SessionStart hook of the Engineer runs with the source clear, and again with the source compact
    Then each text holds the first prompt of the Engineer with its Card, and the communication style guide

  Scenario: A subagent gets the communication guide
    Given a TechLead session and an Engineer session
    When either starts a subagent
    Then the SubagentStart hook gives the subagent the communication style guide

  Scenario: The tool list comes from one place
    Given the TechLead's Scope
    When the session lists its MCP tools
    Then the list is the tools that the Authorizer allows the Scope, as `Conductor.Inputs.API.Tools.list/1` gives them
