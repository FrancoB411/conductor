Feature: Shipped milestones stay visible
  As Franco
  So that I see what each finished milestone delivered
  I want a Shipped panel with the graph of each closed milestone

  Scenario: Franco sees the Shipped panel
    Given the milestones "See all commands in dendral CLI" and "Franco reaches everything from anywhere" are closed
    When Franco opens the Progress page
    Then a Shipped panel below the Milestones panel lists both, newest close first, each with its close date and its done/total count

  Scenario: Franco opens a shipped milestone
    Given the Shipped panel
    When Franco presses the head of "See all commands in dendral CLI"
    Then its drawer rolls open to its dependency graph, with each Card in the Done state

  Scenario: The Owner closes a milestone
    Given an open milestone in the Milestones panel
    When the Owner closes it in Gitea
    Then it leaves the Milestones panel and shows at the top of the Shipped panel within one read of the GitHost Sensor

  Scenario: One title in two repos
    Given the milestone "Ship the graph" in conductor is closed and in Dendral-Platform is open
    When Franco opens the Progress page
    Then "Ship the graph" shows in the Milestones panel only
