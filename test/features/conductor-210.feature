Feature: The TechLead gets the weekly refactor list
  As the TechLead
  So that low code review Scores turn into refactor Cards
  I want one list of the lowest-scored code each week

  Scenario: The weekly list names the lowest Scores
    Given three code reviews of the week with Scores 5, 7 and 9
    When the weekly pass runs
    Then the TechLead's list names the code of Score 5 first, with its reason

  Scenario: An empty week gives an empty list
    Given no code review this week
    When the weekly pass runs
    Then the list is empty and no Command runs
