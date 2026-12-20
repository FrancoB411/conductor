Feature: The approval and its reported changes live on the Card
  As the Owner
  So that a restart neither hides a change nor reports it twice
  I want Conductor to read the approval and the reported changes from its marker comments

  Scenario: The move into Build writes the approval
    Given the Owner moves a Card into Build
    When the GitHost Sensor reads the Card
    Then the Card has one approval comment of Conductor that names the move, the Story, the label and the locked files named

  Scenario: A restart after a reported change
    Given a Card in Build whose Story changed after the move, and Conductor wrote the change comment
    When Conductor starts empty and reads the Card
    Then Conductor writes no second change comment

  Scenario: A change while Conductor was down
    Given a Card in Build with an approval comment, and the Owner changed its label while Conductor was down
    When Conductor starts empty and reads the Card
    Then Conductor writes one change comment for the label

  Scenario: A second move into Build
    Given a Card that went back to Draft and the Owner moved it into Build again
    When the GitHost Sensor reads the Card
    Then Conductor compares the Card with the approval of the second move only

  Scenario: A Deploy hands over while a Card is in Build
    Given a Card in Build with an approval comment and one change comment
    When the standby takes the Lock and reads the Card
    Then Conductor writes no second approval comment and no second change comment
