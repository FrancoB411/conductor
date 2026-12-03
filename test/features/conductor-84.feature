Feature: The Owner approves a Card in two places only
  As the Owner
  So that I decide each thing once and I am told only when something I approved changes
  I want my move into Build to approve the Card as it stands, and the merge of an irreversible Card to be my only other approval

  Scenario: The move into Build approves the Card as it stands
    Given a Card with its text, its Reversible or Irreversible label and its locked files
    When the Owner moves it into Build
    Then the Card runs to its merge with no other approval

  # New since the Owner's approval (Wed 2026-12-02, about 5:45 PM EST; the Owner: "84 ok"). The rule of conductor#49: a change does not stop the Card.
  Scenario: A change of an approved input is reported, and the Card goes on
    Given a Card that the Owner moved into Build
    When its Story, its label or its locked files change
    Then Conductor writes on the Card what changed, and the Card goes on
    And the Owner stops the Card if he wants, by a move back to Draft
    And a change of the label to Irreversible makes the Card wait on the Owner's merge

  Scenario: The Owner merges an irreversible Card
    Given an Irreversible Card with green CI
    When the Card reaches the merge
    Then the Card waits on the Owner's merge
    And a reversible Card, whose merge the Owner's move into Build authorized, is merged by Conductor when its checks pass
