Feature: Conductor finds the Board once
  As the Owner
  So that Conductor stays fast and Gitea stays calm
  I want Conductor to keep the ids of the Board and its columns

  Scenario: The Board is found once
    Given Conductor read the Board a moment ago
    When the Board Sensor reads the Board again
    Then the Gitea Adapter asks Gitea for the Cards, and not for the projects or the columns

  Scenario: A kept id is gone
    Given the Owner deleted a column and made it again
    When Gitea answers 404 for the kept id
    Then the Gitea Adapter finds the Board again in the same read
    And the read gives the Cards of the new column

  Scenario: The Owner renames a column
    Given the kept ids are 10 minutes old
    When the Board Sensor reads the Board
    Then the Gitea Adapter reads the projects and the columns again
