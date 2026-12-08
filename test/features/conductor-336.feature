Feature: The Owner sets a Setting in chat
  As the Owner
  So that I change the Engineer limit from the phone
  I want the TechLead to save a Setting with my grant

  Scenario: The TechLead saves a granted Setting
    Given the Owner wrote "set max_running_cards to 5" in the TechLead chat
    When the TechLead calls set_setting with max_running_cards 5
    Then Conductor saves max_running_cards as 5
    And the next Poller pass reads 5
    And the grant is spent

  Scenario: Conductor refuses a value that the grant does not name
    Given the Owner wrote "set max_running_cards to 5"
    When the TechLead calls set_setting with max_running_cards 6
    Then Conductor refuses the call and names the line the Owner writes to grant it
    And max_running_cards keeps its value

  Scenario: Conductor refuses a value out of range
    Given the Owner wrote "set max_running_cards to 9" and the maximum is 6
    When the TechLead calls set_setting with max_running_cards 9
    Then Conductor refuses the call with the range of the Setting

  Scenario: An Engineer cannot spend the grant
    Given the Owner wrote "set max_running_cards to 5"
    When the Engineer of a Card calls set_setting with max_running_cards 5
    Then Conductor refuses the call
