Feature: A change of the Card costs one review and no fix try
  As the Owner
  So that an answer of the TechLead never stops a Card
  I want one review for each commit and each Card text, and a fix try spent only by a push

  Scenario: Comments arrive while the review of a changed Card runs
    Given a failed review of the newest commit of a Card
    And the TechLead changed the Card's text, so a review of the new text runs
    When two comments arrive on the Card before that review ends
    Then Conductor runs no other review of that commit

  Scenario: A review with no push spends no fix try
    Given a failed review of the newest commit of a Card, with 2 fix tries left
    When the TechLead changes the Card's text and the review of the new text fails
    Then the Engineer still has 2 fix tries
    And the verdict is fail, not stop

  Scenario: A push spends a fix try
    Given three commits of a Card
    When the review of each commit blocks on the same row
    Then the third review gives stop
