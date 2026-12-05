Feature: The Engineer always works from the latest Card state
  As the Owner
  So that each change of the Card state reaches its Engineer with no reminder or prompt from a person or an AI session
  I want the Engineer to act on each change of the Card state

  Scenario: The design review picks a design from the Stop data
    Given the Stops of conductor#53 with the Cause "an input did not reach the Engineer"
    When the TechLead completes the design review
    Then the Owner reads the options and picks one design, recorded in one decision record

  Scenario: A new comment of the TechLead reaches the Engineer
    Given a Card in Build
    When the TechLead posts a comment on the Card or its pull request
    Then the Engineer acts on the comment with no person passing it on

  Scenario: A change to the Card text in Build reaches the Engineer
    Given a Card in Build
    When the Owner changes the text of the Card
    Then the Engineer works from the new text with no person passing it on

  Scenario: A changed Check result or CI result reaches the Engineer once
    Given a Card in Build
    When a Check result or the CI result changes, and then the same result shows again
    Then the Engineer receives the change once, and receives nothing for the repeat
