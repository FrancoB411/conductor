Feature: A milestone holds its Cards from every repo
  As Franco
  So that each milestone's graph shows all its Cards, and I see what is left
  I want Conductor to read a milestone by its title across every repo of the organization

  Scenario: A Card in another repo
    Given the milestone "Franco sees the platform's health and capacity in Monitor" in Dendral-Platform
    And a milestone of the same title in dendral-dashboard that holds dendral-dashboard#240
    When Franco opens the tray of dendral-dashboard#240
    Then its graph shows the Cards of both repos and ends in one milestone node

  Scenario: A Card with no link
    Given a Card of the milestone that waits on no Card and that no Card waits on
    When Franco opens the milestone's graph
    Then that Card links straight to the milestone node
