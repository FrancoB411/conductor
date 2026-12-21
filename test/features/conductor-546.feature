Feature: Conductor's database holds no saved copy of the Card Facts
  As the Owner
  So that no second copy of a Card's state can disagree with Gitea
  I want a migration to drop the card_states table

  Scenario: The migration drops the table
    Given a database with the card_states table and the Expand Card's code
    When the standby runs the migrations
    Then the database has no card_states table, and Conductor starts and reads each Card from Gitea

  Scenario: The shortcut is gone
    Given the merge of this Card
    When the NoShortcuts Check searches the repo for sc-28b9b518
    Then it finds no tag
