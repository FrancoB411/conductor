Feature: The TechLead's to-do list reaches the TechLead's session at once
  As the Owner
  So that no Card waits on a person who does not know it waits
  I want each change of the TechLead's to-do list typed into the TechLead's session, and its reading recorded

  Scenario: A changed list is typed into the TechLead's session between turns
    Given the TechLead's session is between turns and its to-do list holds one item
    When an Engineer asks the TechLead a question on its Card
    Then Conductor types one message with both items, the list's fingerprint and the ask to act
    And the new item is marked new

  Scenario: The list waits for the end of the TechLead's turn
    Given the TechLead's session is in a turn
    When the TechLead's to-do list changes
    Then Conductor types nothing until the turn ends

  Scenario: The TechLead's turn records the list as read
    Given Conductor typed a list with 2 Waits that need the TechLead to act, and 1 quiet ci-running Wait
    When the state line shows the turn of that list start and end
    Then Conductor records the list's fingerprint and the key of each Wait that needs action as read, with the time
    And the next list no longer marks its items new

  Scenario: An item nobody reads reaches the Owner
    Given Conductor typed a list with a new item
    When 10 minutes pass and no read list holds the item
    Then the Owner's list has a not-acknowledged item for it
    And its Delay alert says "The TechLead did not see this"

  Scenario: A Delay that the TechLead can end names the TechLead
    Given a Card whose conductor-error Stop passes its time budget
    When Conductor saves the Delay
    Then its alert says "The TechLead must act, or Conductor has a bug", and it stays on the TechLead's list with no email to the Owner
