Feature: Each Card's tray shows its own milestone and links
  As Franco
  So that I see what waits on what, for any Card I open
  I want the tray built from the Card's own milestone and the organization's links

  Scenario: A Card of another repo shows its links
    Given Dendral-Platform#804 waits on Dendral-Platform#802
    When Franco opens #802 on the Progress page
    Then the drawer of its milestone shows #804 among the Cards that wait on it

  Scenario: A Card shows its own milestone
    Given Dendral-Platform#802 is in the milestone "Franco reaches everything from anywhere"
    When Franco opens #802
    Then its tray links to the drawer of that milestone, which shows its count and its link

  @e2e
  Scenario: The top bar stays on top
    Given an open Card with its tray on the Progress page
    When Franco scrolls the page down
    Then the top bar covers the Card and the tray, and nothing paints over it

  Scenario: A link across repos shows
    Given a Card of one repo waits on a Card of another repo
    When Franco opens either Card
    Then the drawer of their milestone shows the link, each Card with its repo
