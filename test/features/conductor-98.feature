Feature: A move back to Draft withdraws the Owner's approval
  As the Owner
  So that my move into Build always approves the Card as it stands at that move
  I want Conductor to see a Card that leaves Build or Review for Draft

  Scenario: A Card moved back to Draft loses its approval
    Given a Card in Build with an approved copy
    When the Owner moves the Card to Draft
    Then the Board Sensor reports the Card in Draft, and the StateKeeper drops the approved copy

  Scenario: The next move approves the Card as it then stands
    Given a Card that the Owner moved back to Draft and the TechLead then edited
    When the Owner moves it into Build again
    Then Conductor approves the edited Card, and writes no "changed after the move" comment for the edit
