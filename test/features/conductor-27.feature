Feature: A new Engineer starts its work with no dialog on its screen
  As the Owner
  So that a Card I drag into Build never waits on a hand step
  I want Conductor to accept Claude Code's one-time dialogs for the Engineer's own clone before it starts the Engineer

  Scenario: A new Engineer starts with no trust dialog
    Given the Engineer folder that Claude Code does not trust yet
    When the Owner drags a Card into Build
    Then the Engineer's session shows the Card's first prompt at work, and no trust dialog

  Scenario: A trusted Engineer folder does not cover a clone
    Given a Claude Code settings file that trusts the Engineer folder, and not the clone of the Card
    When the Owner drags a Card into Build
    Then the Engineer's session shows the Card's first prompt at work, and no trust dialog
    And the settings file trusts the clone of the Card

  Scenario: Each new Card adds one trust entry
    Given an Engineer that runs for one Card
    When the Owner drags a second Card into Build
    Then its Engineer starts with no trust dialog
    And the settings file has one more entry, the clone of the second Card

  Scenario: A restart of the same Card changes no Claude Code setting
    Given an Engineer that ran for a Card, and its clone that Claude Code trusts
    When Conductor starts the Engineer of the same Card again
    Then its Engineer starts with no trust dialog, and Conductor changes no Claude Code setting

  Scenario: Conductor keeps every other Claude Code setting
    Given a Claude Code settings file with other projects, MCP servers and a login
    When Conductor starts an Engineer
    Then the file holds the same values as before, plus the trust of the Engineer's clone
