Feature: The TechLead starts with its homework rule and the style guide, and shows a check it really read
  As the Owner
  So that each proposal rests on a line of a file the TechLead read, and each reply follows the style guide
  I want the homework rule and the style guide at each start, a reminder at each line I type, and a Stop scan that checks each Checked quote

  Scenario: The start text holds the homework rule, then the style guide
    Given the homework rule in priv/prompts/tech_lead/session_start.md and communication-style-guide.md at master of dendral/guides
    When a TechLead session starts or is cleared
    Then its start text holds the homework rule first, then the style guide in full, then the Commands of the prompt
    And the start text has fewer than 9,500 characters

  Scenario: An edit of the prompt file reaches the next start
    Given the Owner changes the homework rule in priv/prompts/tech_lead/session_start.md
    When the next TechLead session starts
    Then its start text holds the new rule

  Scenario: Each line of the Owner gets the reminder
    Given the reminder in priv/prompts/tech_lead/reminder.md
    When the Owner types a line in the TechLead's chat
    Then the UserPromptSubmit hook adds the reminder as context
    And a line that names a grant still grants

  Scenario: A Checked item that is not a repo file is refused
    Given a TechLead proposal that ends with "Checked: handoff/2026-12-07-0939-tech-lead.md:3 "the next step""
    When the turn ends
    Then the Stop scan refuses the reply and says that each item names a file of a repo

  Scenario: A reply that proposes nothing needs no Checked line
    Given a TechLead reply that answers a status question and proposes no fix
    When the turn ends
    Then the Stop scan lets the reply through
