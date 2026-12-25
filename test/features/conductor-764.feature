Feature: One lost hook never makes a working Engineer look dead
  As the TechLead
  So that I restart only an Engineer that is really gone
  I want each tool call of a session to prove that the session works

  Scenario: The first hook of an Engineer is lost
    Given an Engineer whose first prompt hook never reached Conductor
    When a tool call of its session ends
    Then Conductor shows the Engineer as working
    And the Card has no item "Engineer did not start"

  Scenario: The item is open already
    Given a Card with the open item "Engineer did not start"
    When a tool call of the new session ends
    Then the item ends, and the Card shows the Engineer as working

  Scenario: The Engineer is really gone
    Given a start of an Engineer whose session sends no hook
    When the start budget passes
    Then the Card has the item "Engineer did not start", as today

  Scenario: A subagent ends a tool call
    Given an Engineer with no known state
    When a tool call of one of its subagents ends
    Then Conductor shows the Engineer as working

  Scenario: An old session sends a late hook
    Given an Engineer whose Card has a newer session
    When a hook of the older session arrives
    Then the state of the newer session stays the same
