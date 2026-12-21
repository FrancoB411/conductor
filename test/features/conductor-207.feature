Feature: The Owner gets a Delay alert
  As the Owner
  So that I learn of a Delay without watching the Board
  I want one message for each Delay

  Scenario: A Delay sends one message
    Given a Stop of Cause owner-decision that passes its Time budget
    When the StateKeeper records the Delay
    Then the Activepieces Adapter posts one message that names the Card, the Cause and the start

  Scenario: No URL set sends nothing and fails nothing
    Given no Activepieces URL in the settings
    When a Delay is recorded
    Then Conductor sends nothing, writes nothing on the Card, and logs one warning
