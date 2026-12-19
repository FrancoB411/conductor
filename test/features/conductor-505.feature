Feature: Conductor's Gitea links name git.dendral.net
  As the Owner
  So that I open each link from any device in one click
  I want every Gitea link that Conductor writes to start with https://git.dendral.net/

  Scenario: The to-do list links a Card
    Given a Card that waits on the Owner
    When Conductor writes the TechLead's to-do list
    Then the Card's link starts with https://git.dendral.net/

  Scenario: Conductor still reaches Gitea on the workstation
    Given Conductor calls Gitea at http://127.0.0.1:3000
    When Conductor reads a Card
    Then the call succeeds, and the html_url of the answer starts with https://git.dendral.net/
