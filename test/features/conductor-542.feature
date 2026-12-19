Feature: An unread Card keeps its open Stop
  As the Owner
  So that I get each Delay email once, and no false "waiting on the Owner"
  I want Conductor to keep a Card's open Stop until it reads the Card's Facts from Gitea

  Scenario: Conductor starts empty while a Stop is open
    Given a Card with an open Stop that became a Delay, and the StateKeeper holds no Facts of the Card
    When the first Clock Fact comes
    Then the Stop stays open with the same id, and Conductor picks no report_delay Command

  Scenario: The Board Sensor reads the Card
    Given a Card with an open Stop, and the StateKeeper holds no Facts of the Card
    When the Board Sensor reads the Card from Gitea, and the Card still waits on the same Cause
    Then the Stop stays open with the same id

  Scenario: The Engineer opened a pull request that Conductor has not read
    Given an idle Engineer of a Card in Build whose newest hook came after the GitHost Sensor's newest read of the Card
    When a Clock Fact comes
    Then the Card gets no owner-decision Stop
