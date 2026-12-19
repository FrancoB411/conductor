Feature: The Stop hook refuses a long prose sentence
  As the Owner
  So that I read each TechLead reply fast and catch a wrong design from its words
  I want each prose sentence of a reply to have at most 25 words

  Scenario: A long sentence
    Given a TechLead reply with a prose sentence of 30 words
    When the Stop hook scans the reply
    Then the scan refuses it and quotes the start of the long sentence

  Scenario: Code and tables do not count
    Given a TechLead reply whose only long lines are in a code block, a table or a link
    When the Stop hook scans the reply
    Then the scan passes
