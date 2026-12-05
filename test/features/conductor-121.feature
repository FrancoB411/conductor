Feature: The EngineerState Sensor
  As the Owner
  So that Conductor acts on what each Engineer really does
  I want the Engineer's hooks to reach the API as Facts

  Scenario: An Engineer that asks the Owner stays asking
    Given an Engineer whose session shows a question to the Owner
    When a subagent tool of the same session ends
    Then the StateKeeper still records the Engineer as asking

  Scenario: Two hooks at once lose no state
    Given two hooks of one session that fire at the same time
    When each one reports its state
    Then the StateKeeper records both states in order
