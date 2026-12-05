Feature: No secret or session path reaches the Owner
  As the Owner
  So that I never rotate a secret or run a command on the wrong path
  I want each reply and tool output scanned before I see it

  Scenario: A reply with a secret pattern is refused
    Given a TechLead reply that holds a string that matches a secret pattern
    When the session ends its turn
    Then the Stop hook refuses the reply and names the pattern, not the value

  Scenario: A tool output with a session path is flagged
    Given a tool output that holds /home/dendral-session
    When the PostToolUse hook runs
    Then the hook tells the session not to show that path to the Owner
