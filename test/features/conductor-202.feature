Feature: The Building label follows the running Engineer
  As the Owner
  So that the Building label never shows work that is not going on
  I want Conductor to remove the label at each pass when no Engineer runs or starts on the Card

  Scenario: An Engineer exits on a Card in Build
    Given a Card in Build with the Building label
    When its Engineer session ends and the Engineers Sensor reads no running Engineer
    Then Conductor removes the Building label once

  Scenario: A restarted Engineer gets the label again
    Given the same Card with no label
    When Conductor starts its Engineer again
    Then the Card has the Building label

  Scenario: An Engineer ends while Conductor is down
    Given a Card in Build with the Building label, and its Engineer ended while Conductor was down
    When Conductor restarts and the Engineers Sensor reads the sessions
    Then Conductor removes the Building label of the Card

  Scenario: A restart of the Engineer keeps its label
    Given a Card in Build whose RestartEngineer Command runs
    When the Engineers Sensor finds no session of the Card
    Then Conductor leaves the Building label on the Card

  Scenario: A running Engineer keeps its label
    Given a Card in Build whose Engineer runs
    When the Engineers Sensor reads the sessions
    Then Conductor picks no removal of the Building label
