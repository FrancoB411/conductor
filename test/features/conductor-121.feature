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

  Scenario: An Engineer that waits for a person in plain text is asking
    Given an Engineer of a Card in Build with no pull request
    When its turn ends with the text "I'm blocked on this Card. A person must change AGENTS.md."
    Then the StateKeeper records a tech-lead-decision Stop for the Card
