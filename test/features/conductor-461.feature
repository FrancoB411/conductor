Feature: A yes grants only the visible offer
  As the Owner
  So that a bare "yes" grants only the move that I saw asked
  I want Conductor to read the offer from the last line of the TechLead's last reply

  Scenario: Yes to the asked move
    Given the TechLead's last reply ends with the line "Start card conductor#460: The milestone is the Epic?"
    When the Owner types "yes"
    Then the TechLead may move conductor#460 into Build once

  Scenario: Yes to another question
    Given the TechLead's last reply ends with "Shall I file a follow-up Card?"
    When the Owner types "yes"
    Then Conductor grants nothing

  Scenario: An old offer
    Given the TechLead's reply before the last one ended with "Start card conductor#460: The milestone is the Epic?"
    And its last reply asked nothing
    When the Owner types "yes"
    Then Conductor grants nothing

  Scenario: The offer outlives a restart
    Given the TechLead's last reply ends with "Start card conductor#460: The milestone is the Epic?"
    And Conductor restarted after that reply
    When the Owner types "yes"
    Then the TechLead may move conductor#460 into Build once
