Feature: The Engineer hears of no edit of its own Read-back
  As the Owner
  So that an Engineer spends no turn on its own write
  I want a change of only the Read-back section to give no notice

  Scenario: The Engineer writes its Read-back
    Given a Card in Build whose Read-back is empty
    When the Engineer writes the Read-back section
    Then Conductor sends no notify_engineer

  Scenario: The TechLead changes another section
    Given a Card in Build with a Read-back
    When the TechLead changes the Implementation Plan and the Read-back
    Then Conductor tells the Engineer of a card_changed Input that names the Implementation Plan only

  Scenario: The TechLead changes the Story
    Given a Card in Build
    When the TechLead changes the Story
    Then Conductor tells the Engineer of a card_changed Input that names the Story
