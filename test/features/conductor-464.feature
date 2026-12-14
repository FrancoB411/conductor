Feature: A Card whose work is over has no Engineer
  As Franco
  So that no Engineer runs, costs and shows on my page for a Card that is over
  I want one rule for "the work is over" and a stop that catches every route

  Scenario: An issue closed in Build stops its Engineer
    Given a Card in Build whose Engineer runs
    When its issue is closed
    Then Conductor stops the Engineer within one Poller pass
    And the Card has no session-not-ended Stop after the stop

  Scenario: A missed close still stops the Engineer
    Given a Card whose issue was closed while Conductor was down
    When Conductor starts and its Poller runs
    Then Conductor stops the Card's Engineer

  Scenario: Stops and stopping agree
    Given any Card state
    When the Stops rule gives session-not-ended
    Then the CommandPicker picks stop_engineer for that Card
