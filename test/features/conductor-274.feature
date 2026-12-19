Feature: The Fresh Start of red CI names the red commit
  As the Owner
  So that a Card with red CI never waits on a person
  I want the Engineer's Fresh Start to name the red commit and the tool that reads its failed checks

  Scenario: A second red commit gives a Fresh Start that names the tool ci_log
    Given a Card in Build whose pull request has one red commit
    When CI fails on a second commit
    Then the Engineer's session gets the first prompt
    And then a prompt that names the second commit and the tool ci_log

  Scenario: The Fresh Start waits for the end of the Engineer's turn
    Given a Card whose Engineer is in a turn
    When CI fails on a second commit
    Then Conductor types nothing into the session until the Engineer ends its turn
