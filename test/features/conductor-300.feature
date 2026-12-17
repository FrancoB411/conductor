Feature: The code review reads every rule marked checked by review
  As the Owner
  So that a rule the review must keep is never hidden from it
  I want the checklist to hold each guide section with a checked by review line

  Scenario: A section with a checked by review line becomes a checklist row
    Given a guide section of dendral/guides that holds a line "(checked by review: the review reads it)"
    When Conductor reviews a Card's pull request
    Then the checklist has a RULE row for that section, with its text

  Scenario: A section with no checked by review line is not a row
    Given a guide section with no checked by review line
    When Conductor reviews a Card's pull request
    Then the checklist has no RULE row for that section
