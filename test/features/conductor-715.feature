Feature: A finished milestone says where it is still open
  As the Owner
  So that I trust the list of active milestones
  I want the Progress page to name each repo that holds a finished milestone open

  Scenario: One repo still holds the milestone open
    Given the milestone "One source of truth" is closed in conductor and open in guides
    And each of its Cards is closed
    When the Owner opens the Progress page
    Then the row of the milestone says "All Cards done, still open in guides"
    And "guides" links to the milestone in guides

  Scenario: The milestone still has an open Card
    Given the milestone "One source of truth" is open in conductor and in guides
    And one of its Cards is open
    When the Owner opens the Progress page
    Then the row of the milestone names no repo
