Feature: A Card in Build always has an Engineer
  As the Owner
  So that my move into Build starts the work, whatever the Card's past
  I want Conductor to start an Engineer for a Card in Build that has none, with or without a pull request

  Scenario: A Card with an open pull request and no Engineer
    Given a Card in Build whose pull request is open and no Engineer runs on it
    When the CommandPicker walks the Card
    Then Conductor starts its Engineer once, and the Engineer reads the open pull request

  Scenario: A status that is not CI does not make CI red
    Given a pull request whose CI checks all pass, and an old status "hold" that failed
    When the GitHost Sensor reads the pull request
    Then the Card's CI is green
