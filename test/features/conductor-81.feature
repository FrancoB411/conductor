Feature: Each AI session gets its context at each start, restart, clear and compaction
  As the Owner
  So that each session communicates by the guide, knows its tools and works on its task with no correction from me
  I want each session given the communication guide, the guides, its tool list and its task each time it starts or loses its context

  Scenario: The TechLead gets its context after a /clear
    Given a TechLead session with a dated hand-off in the vault
    When the Owner clears the session
    Then the TechLead gets the communication style guide, the guides, its tool list and its newest dated hand-off, in that order

  Scenario: A compacted or restarted session gets the same context
    Given a long TechLead or Engineer session
    When the AI Coding Tool compacts it, or the session restarts
    Then the session gets the same context again before its next answer

  Scenario: An Engineer starts with its context
    Given a Card in Build
    When Conductor starts or restarts the Engineer
    Then its first prompt gives the communication style guide, the design guides, its tool list and its Card

  Scenario: The tool list comes from one place
    Given the tool policy of conductor#72
    When any session gets its tool list
    Then each tool has one line that names the job it does, and the list matches the policy

  Scenario: A subagent gets its context
    Given a TechLead that starts a subagent
    When the subagent starts
    Then it gets the communication style guide and its tool list, and each path its brief names exists
