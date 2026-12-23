Feature: Conductor reads and merges a real Card of its Gitea project
  As the Owner
  So that the Conductor loop works on real Cards, and only on its own
  I want Conductor to read a Card's column and pull request from Gitea, and merge it

  Scenario: Conductor reads the column of a Card
    Given a Card in the Build column of the Conductor project
    When a Sensor reads the Card
    Then Conductor shows the column Build

  Scenario: Conductor reads the pull request of a Card
    Given a Card whose pull request says "Closes" the Card in its first line, and whose CI passed
    When a Sensor reads the Card
    Then Conductor shows the pull request with its newest commit and the CI result success

  Scenario: A Card with no pull request
    Given a Card of the Conductor project with no pull request
    When a Sensor reads the Card
    Then Conductor shows that the Card has no pull request

  Scenario: Conductor merges at the commit that CI checked
    Given a Card whose pull request passed CI at commit A
    When the Engineer pushes commit B, and then the MergePullRequest Command runs for commit A
    Then Gitea does not merge the pull request, and the Command stops with a reason that names the commit

  Scenario: Conductor never merges a Card of another project
    Given a Card on the Cards board of the harness
    When the MergePullRequest Command runs for it
    Then Conductor merges nothing, and the error names the project
