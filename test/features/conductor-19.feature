Feature: Conductor's merge is proven against the real Gitea
  As the Owner
  So that Conductor merges only the commit that CI checked
  I want one recorded merge that works and one that Gitea refuses for a newer commit

  Scenario: Conductor merges at the commit that CI checked
    Given a pull request of a Card in the Conductor project, whose newest commit is A
    When the MergePullRequest Command runs for commit A
    Then Gitea merges the pull request

  Scenario: Conductor merges nothing at an older commit
    Given a pull request of a Card in the Conductor project, whose newest commit is B
    When the MergePullRequest Command runs for commit A
    Then Gitea does not merge the pull request, and the Command stops with a reason that names commit A
