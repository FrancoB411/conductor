Feature: Each stopped Card names the one Actor who ends it, and only that Actor hears of it
  As the Owner
  So that every alert I get needs me, and every question reaches the Actor who can answer it
  I want one answer to "who does this wait on" for the words, the to-do lists and the emails

  Scenario: An Engineer's question reaches the TechLead
    Given the Engineer of a Card in Build has a question for the TechLead
    When the Engineer calls the question tool
    Then the tool policy refuses the call and tells it to write the question as a Card comment and end its turn
    And the Card waits on the TechLead, and the TechLead's to-do list quotes the question

  Scenario: A wait on CI past its budget does not email the Owner
    Given a ci-running Stop past its budget
    When the Clock Fact comes
    Then the TechLead's to-do list shows it, and no email goes to the Owner

  Scenario: Two Cards blocked by one Card raise one item
    Given two Cards blocked by one Card in Review
    When their budgets pass
    Then no email goes to the Owner, and the blocker's own Stop names who acts

  Scenario: The Owner's own decision emails the Owner
    Given an Irreversible Card that waits on the Owner's merge approval
    When its budget passes
    Then the Owner gets one email for it
