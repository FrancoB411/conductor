Feature: Conductor remembers its Cards across a restart
  As the Owner
  So that a restart of Conductor changes nothing on the Board
  I want the StateKeeper to save the Facts of each open Card and read them back when it starts

  Scenario: The StateKeeper knows each Card after a restart
    Given a Card in Review with an open pull request whose CI passed
    When Conductor restarts
    Then the StateKeeper gives the Card's Facts and Stage before the next reconcile

  Scenario: A restart publishes no Event for a Card that did not change
    Given a Card whose Facts did not change while Conductor was down
    When Conductor restarts and the next reconcile reads the same Facts
    Then the StateKeeper publishes no Event for the Card, and no Command is picked

  Scenario: A Card that changed while Conductor was down
    Given a Card whose pull request got a new commit while Conductor was down
    When the next reconcile reads the new commit
    Then the StateKeeper publishes one Event for the Card

  Scenario: The StateKeeper starts with no saved Facts
    Given no saved Facts
    When Conductor starts
    Then the StateKeeper starts empty and records each Card at the next reconcile, as today
