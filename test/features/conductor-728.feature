Feature: Conductor merges only the newest commit of a branch
  As the TechLead
  So that each Conductor error on my list is a real one
  I want a merge of an old commit to end with no error and no second try

  Scenario: The branch moved before the merge
    Given a Card in Review whose merge names the commit A
    And the branch of its pull request now ends at the commit B
    When the Command merge_pull_request runs
    Then it sends no merge to the Git host
    And it does not update the branch
    And Oban runs it no more
    And the Card has no conductor-error Stop

  Scenario: The new commit merges by itself
    Given the Command for the commit A ended
    When the CI of the commit B is green
    Then Conductor merges the pull request at the commit B
