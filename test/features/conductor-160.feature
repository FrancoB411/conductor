Feature: A pull request reaches its Card by the GitHost's own link
  As the Owner
  So that no Card waits in Build with a green pull request, and every Card closes on its merge
  I want Conductor to link a pull request to its Card by the same forms that the GitHost closes on

  Scenario: The short form links and closes
    Given an open pull request in the Card's repo whose body says "Closes #<n>"
    When Conductor reads the Card
    Then the Card's Facts name that pull request
    And the Card moves to Done when the pull request merges

  Scenario: A form the GitHost does not close on is a Stop
    Given an open pull request on branch "*/<n>-*" whose body says "Closes conductor#<n>"
    When Conductor reads the Card
    Then the Card's Facts name no pull request
    And Conductor records a Stop "pull-request-unlinked" that names the pull request and the form "Closes #<n>"

  Scenario: An edit that removes the keyword removes the link
    Given a pull request whose link the GitHost set to "neutered"
    When Conductor reads the Card
    Then the Card's Facts name no pull request

  Scenario: The repair closes a Card whose merged pull request lost its link
    Given an open Card with a merged pull request on branch "*/<n>-*" and no "closes" link
    When the repair runs
    Then the Card is closed with a comment that names the pull request, and it reaches Done
