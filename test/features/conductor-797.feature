Feature: Conductor reads only the Cards that changed
  As the Owner
  So that the server has room for its apps and the drawings stay fresh
  I want Conductor to read a Card again only when it changed

  Scenario: Nothing changed
    Given Conductor read every Card once
    When the next pass runs and no Card changed
    Then Conductor sends Gitea at most 3 requests
    And the roadmap and the milestones show the same as before

  Scenario: A person links a blocker on Gitea's website
    Given Conductor read every Card once
    When the Owner links a blocker to a Card on Gitea's website
    Then the next pass reads the dependencies of that Card
    And the milestone graph shows the new link

  Scenario: A blocker closes
    Given a Card that waits on a blocker
    When the blocker closes
    Then after the next pass the Card no longer waits on it

  Scenario: A new Card
    Given Conductor read every Card once
    When the TechLead files a Card in an open milestone
    Then after the next pass the milestone shows the Card and its new count

  Scenario: Gitea did not answer for a while
    Given two Cards changed while Conductor could not reach Gitea
    When the next pass succeeds
    Then it reads both Cards

  Scenario: A deleted Card
    Given a Card that a person deleted in Gitea
    When the full read of the hour runs
    Then no graph shows that Card
