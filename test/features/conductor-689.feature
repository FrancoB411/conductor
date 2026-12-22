Feature: An Engineer keeps its Card after a Deploy
  As the Owner
  So that a Deploy never makes a working Engineer look dead
  I want the Engineers Sensor to name each Engineer's Card with its real capitals, or to wait until it can

  Scenario: A Deploy while an Engineer of Dendral-Platform works
    Given the Engineer session card-dendral-platform-679 runs for Dendral-Platform#679
    And Conductor starts and has not read the Board yet
    When the Engineers Sensor reads the sessions
    Then it sends no Engineers Fact that names dendral-platform#679
    And Dendral-Platform#679 gets no engineer-waiting and no engineer-not-started Stop

  Scenario: After the first Board read
    Given the first Board read after a start holds Dendral-Platform#679
    When the Engineers Sensor reads the sessions
    Then the Engineers Fact names Dendral-Platform#679 with its capitals
