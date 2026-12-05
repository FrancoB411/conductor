Feature: Conductor validates a Card's spec before Build
  As the Owner
  So that an Engineer starts only from a Card it can build
  I want a Card with a missing section or a broken Story to stay in Draft

  Scenario: A Card with a broken Story stays in Draft
    Given a Card in Draft whose Story has a Scenario with no Then step
    When the Owner moves it into Build
    Then SpecValid gives Fail, no Engineer starts, and the TechLead's to-do list names the Card and the failed rule

  Scenario: A semantic finding warns and does not stop
    Given a Card that passes the syntactic rules and holds two statements that contradict
    When Conductor validates it
    Then Conductor posts the finding for the TechLead, and the Card goes on
