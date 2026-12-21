Feature: Conductor's guides name only the parts that exist
  As the Owner
  So that the code review checks code against true text
  I want each part that a guide names to exist in the code

  Scenario: The guides name the real Sensors
    Given the guides at master after the merge
    When a reader looks for the Sensor that reads session tokens
    Then the guides name session_end.ex, and no guide names a TokenCounter

  Scenario: The ReviewToDone table lists every Check
    Given card-lifecycle.md at master after the merge
    When a reader compares the ReviewToDone table with review_to_done.ex
    Then the table lists the same 2 Checks in the same order

  Scenario: Every text says the end of a Card deletes its user
    Given the guides and the module docs at master after the merge
    When a reader looks for what happens to the Linux user when a Card's work ends
    Then each text says that Conductor deletes the user, its home and its clone, whatever the clone holds
