Feature: One CI round for one push
  As the Owner
  So that I see how fast CI is
  I want each CI round counted once, with its true length

  Scenario: A Comment comes while CI runs
    Given a Card in Build with an open ci-running Stop
    When the TechLead writes a Comment, and the Engineer answers it with no push
    Then the Card keeps its one ci-running Stop, from its first start
    And the Performance tray counts one CI round

  Scenario: Conductor runs a Command while CI runs
    Given a Card in Build with an open ci-running Stop
    When Conductor runs notify_engineer for the Card, within the acting budget
    Then the Card keeps its one ci-running Stop

  Scenario: The Engineer pushes again
    Given a Card in Build with an open ci-running Stop
    When the Engineer pushes a new commit
    Then the Stop ends, and the wait on the new CI is a second Stop
    And the Performance tray counts two CI rounds

  Scenario: CI hangs, and Comments come
    Given a ci-running Stop that is 29 minutes old, with a time budget of 30 minutes
    When the Engineer answers a Comment with no push, and 2 minutes pass
    Then the Stop is a Delay
