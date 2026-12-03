Feature: ObanUniqueJob runs only the new form of the move Card Command
  As the Owner
  So that no shortcut stays in the code after its reason is gone
  I want the old-form clause removed, with no wait on a count

  Scenario: Leftover old-format move jobs are cancelled
    Given a "move Card" job in the old format that has not run
    When this Card deploys
    Then Conductor cancels that job
    And if the move is still needed, the CommandPicker queues it again in the new format

  Scenario: The old form leaves the code
    Given this Card's pull request
    When the Engineer removes the old-form clause and the count
    Then no `shortcut:` tag names this Card, and every move Card test passes with the new form only
