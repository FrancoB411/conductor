Feature: The Checked line closes the reply
  As the Owner
  So that I read the answer first and can still see what the TechLead checked
  I want the Checked line at the end of each reply that proposes a change

  Scenario: The Checked line is the last line
    Given a TechLead reply that proposes a fix and ends with a Checked line whose quotes are at their lines on master
    When the Stop hook scans the reply
    Then the scan passes

  Scenario: The Checked line is missing
    Given a TechLead reply that proposes a fix and has no Checked line at its end
    When the Stop hook scans the reply
    Then the scan refuses it and says to end the reply with a Checked line

  Scenario: A quote is wrong
    Given a TechLead reply whose last-line Checked item quotes text that is not at its line on master
    When the Stop hook scans the reply
    Then the scan refuses it, as today
