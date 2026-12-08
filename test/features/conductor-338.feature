Feature: The TechLead links and unlinks the Cards that a Card waits on
  As the Owner
  So that a Card waits only on the Cards it really needs, also when I am on the phone
  I want the TechLead to link and unlink a Card's dependencies with Conductor tools

  Scenario: The TechLead unlinks a stale dependency
    Given a Card in Build that waits on another Card
    When the TechLead calls unlink_blocker with the Card and the other Card
    Then the GitHost no longer lists the other Card as a blocker of the Card
    And the blocked Stop of the Card ends at the next pass

  Scenario: The TechLead links a dependency
    Given two Cards
    When the TechLead calls link_blocker with the first Card and the second Card
    Then the GitHost lists the second Card as a blocker of the first Card

  Scenario: An Engineer may not change a dependency
    Given an Engineer's Scope
    When it sends link_blocker or unlink_blocker
    Then the Authorizer refuses it
