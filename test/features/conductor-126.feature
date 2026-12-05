Feature: The tool policy closes the gaps of its first build
  As the Owner
  So that a grant lifts a rule everywhere, and the policy reads its facts from the StateKeeper
  I want each shortcut of the tool policy gone

  Scenario: A new session gets the live grants
    Given the Owner's live grant lifts a rule for an Account
    When Conductor starts a new session for that Account
    Then the session's settings do not hold that rule

  Scenario: The Engineer settings allow a file that the Card names
    Given a Card whose spec names AGENTS.md as a deliverable
    When Conductor writes the Engineer's settings
    Then the settings do not deny an edit of AGENTS.md
