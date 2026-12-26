Feature: Each email asks the Owner for one act
  As the Owner
  So that I never miss the email that needs me
  I want an email only when nobody else can act

  Scenario: A capacity signal passes its budget
    Given a capacity signal that passes its budget
    When the TechLead reads the to-do list in time
    Then the TechLead's to-do list names the signal
    And the Owner gets no email

  Scenario: The TechLead does not read the list
    Given a capacity signal past its budget on the TechLead's to-do list
    When the TechLead does not read the list in time
    Then the Owner gets one email that says that the TechLead does not answer

  Scenario: A Card waits on the Owner
    Given a Card that waits on a decision of the Owner past its time budget
    When Conductor alerts the Owner
    Then the first line of the email names the one act of the Owner
    And the email links to the Card

  Scenario: The same Card still waits
    Given the Owner got an email for a Card less than 24 hours ago
    When the Card changes and still waits on the Owner
    Then the Owner gets no second email for it
