Feature: The Building label follows the running Engineer
  As the Owner
  So that the Building label never shows work that is not going on
  I want Conductor to remove the label when the Card's Engineer stops

  Scenario: An Engineer exits on a Card in Build
    Given a Card in Build with the Building label
    When its Engineer session ends and the Engineers Sensor reads no running Engineer
    Then Conductor removes the Building label once

  Scenario: A restarted Engineer gets the label again
    Given the same Card with no label
    When Conductor starts its Engineer again
    Then the Card has the Building label
