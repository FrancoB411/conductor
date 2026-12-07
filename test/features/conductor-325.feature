Feature: The Owner grants a move into Build in chat
  As the Owner
  So that I start a Card from the phone
  I want the TechLead to move a Card into Build with my grant

  Scenario: The TechLead moves a granted Card into Build
    Given the Owner wrote "move conductor#322 into Build" in the TechLead chat
    And conductor#322 is in Draft
    When the TechLead calls move_into_build for conductor#322
    Then the GitHost moves conductor#322 into Build
    And the Action log of conductor#322 names the Owner's line as the Reason
    And the grant is spent

  Scenario: Conductor refuses a move with no grant
    Given no live grant names conductor#46
    When the TechLead calls move_into_build for conductor#46
    Then Conductor refuses the call and names the line the Owner writes to grant it
    And conductor#46 stays in its column

  Scenario: One line grants several Cards
    Given the Owner wrote "move conductor#322, conductor#203 and conductor#46 into Build"
    When the TechLead calls move_into_build for each of them
    Then each Card moves into Build once

  Scenario: An Engineer cannot spend the grant
    Given the Owner wrote "move conductor#322 into Build"
    When the Engineer of a Card calls move_into_build for conductor#322
    Then Conductor refuses the call
