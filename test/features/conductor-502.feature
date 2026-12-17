Feature: Conductor reads the new words for enforced rules
  As the Owner
  So that each word tells the reader what the code does
  I want Conductor to read "Enforced Rules" and "checked by review"

  Scenario: A Card with the new heading passes SpecValid
    Given a Card with the section "### Enforced Rules" and no section "### Rules It Keeps"
    When Conductor walks the Card
    Then SpecValid passes the Card, and the Engineer's first prompt lists each line of Enforced Rules

  Scenario: A Card with the old heading still passes
    Given a Card with the section "### Rules It Keeps"
    When Conductor walks the Card
    Then SpecValid passes the Card

  Scenario: The code review reads a guide rule with the new marker
    Given a guide section that ends with "(checked by review: the review reads this section)"
    When Conductor's code review builds its checklist
    Then the checklist has that section as a RULE row
