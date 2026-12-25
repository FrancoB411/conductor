Feature: Each refusal has a count
  As the Owner
  So that I drop only the rules that cost more than they protect
  I want Conductor to count each refusal by its rule

  Scenario: The tool policy refuses a command
    Given an Engineer calls a tool that the rule "push_master" refuses
    When Conductor answers the hook
    Then the count of "push_master" for Engineers grows by one for today

  Scenario: The Stop hook refuses a reply
    Given a reply of the TechLead breaks the rules "sentence-length" and "card-title"
    When Conductor refuses the reply
    Then the count of each of the two rules grows by one

  Scenario: The scan of a tool output finds something
    Given a tool output holds a session path
    When Conductor warns the session
    Then the count of the scan grows by one for that finding

  Scenario: The TechLead reads the counts
    Given refusals on three days
    When the TechLead asks for the refusals of the last 7 days
    Then it gets one line for each rule: the rule, the role and the count
    And no line holds a command, a reply or a secret

  Scenario: The count cannot be saved
    Given the database refuses a write
    When the tool policy refuses a command
    Then the session still gets the refusal in time
