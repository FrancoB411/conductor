Feature: Conductor measures how legibly the writers write
  As the Owner
  So that fewer bugs get past my review through unclear words
  I want to see each day's rule breaks per 100 sentences on the Progress page

  Scenario: The Owner sees today's rule breaks
    Given the TechLead and the Engineers wrote 200 sentences today
    And 6 of those sentences break a rule of the communication guide
    When the Owner opens the Progress page
    Then "Rule breaks per 100 sentences" shows 3

  Scenario: A scenario of a Card counts as prose
    Given the Story of a Card holds a Then step of 30 words
    When the Measures Sensor reads the Card
    Then Conductor counts one rule break for that step

  Scenario: Code is no prose
    Given a comment holds a shell block with a line of 40 words
    When the Measures Sensor reads the comment
    Then Conductor counts no rule break for that line

  Scenario: Conductor's own comments do not count
    Given Conductor wrote a code review comment today
    When the Measures Sensor reads the comment
    Then Conductor counts none of its sentences

  Scenario: A day with no text is not measured
    Given nobody wrote a reply, a Card or a comment today
    When the Owner opens the Progress page
    Then "Rule breaks per 100 sentences" shows "not measured"
