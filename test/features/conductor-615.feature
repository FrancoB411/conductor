Feature: Conductor's database holds no copy of Gitea's merge times
  As the Owner
  So that no second copy of a merge time can disagree with Gitea
  I want a migration to drop the merge_times table

  Scenario: The migration drops the table
    Given a database with the merge_times table and the code of card conductor#537
    When the standby runs the migrations
    Then the database has no merge_times table, and Conductor starts and computes the merge budget from Gitea

  Scenario: The shortcut is gone
    Given the merge of this Card
    When the NoShortcuts Check searches the repo for the shortcut tag that card conductor#537 adds for merge_times
    Then it finds no tag
