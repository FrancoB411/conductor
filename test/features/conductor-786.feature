Feature: Conductor refuses a reply in which data acts
  As the Owner
  So that I see who or what caused each thing
  I want the TechLead to write that code and people act, and that data only contains, is or has

  Scenario: Data acts in a reply
    Given a reply of the TechLead with the sentence "The Card waits in Review."
    When the TechLead ends its turn
    Then the Stop hook refuses the reply
    And the reason names "The Card waits" and the rule: code and people act, data contains, is or has

  Scenario: Code acts in a reply
    Given a reply of the TechLead with the sentence "The Command update_branch changed the Card."
    When the TechLead ends its turn
    Then the Stop hook accepts the reply

  Scenario: Data has a state in a reply
    Given a reply of the TechLead with the sentence "The Card contains a Story."
    When the TechLead ends its turn
    Then the Stop hook accepts the reply

  Scenario: The Actor stands before the data
    Given a reply of the TechLead with the sentence "The Engineer of the Card waits for an answer."
    When the TechLead ends its turn
    Then the Stop hook accepts the reply
