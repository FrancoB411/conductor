Feature: A merge job ends when its pull request is merged
  As the Owner
  So that no job of a Done Card retries for days
  I want a Command that finds its pull request merged to succeed

  Scenario: A merge finds its pull request merged
    Given a merge job of a Card at an old commit
    And Gitea merged the Card's pull request at a newer commit
    When Oban runs the merge job
    Then the job is completed

  Scenario: A merge that Gitea did but answered 500
    Given Gitea answered 500 to the merge of a Card and merged its pull request
    When Oban runs the merge job again
    Then the job is completed

  Scenario: An update finds its pull request merged
    Given an update job of a Card whose pull request is merged
    When Oban runs the update job
    Then the job is completed

  Scenario: A Card with no pull request
    Given a merge job of a Card that has no pull request
    When Oban runs the merge job
    Then the job is cancelled
