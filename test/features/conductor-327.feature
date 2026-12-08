Feature: An Engineer starts for a Card of any repo of the Board
  As the Owner
  So that every repo of the Board runs on Conductor
  I want Conductor to start the Engineer of a Card whose repo name has capitals

  Scenario: The Engineer of a Card of Dendral-Platform starts
    Given the Card Dendral-Platform#716 is in Build
    When Conductor starts its Engineer
    Then the Linux user and the Account are card-dendral-platform-716
    And the Engineer starts

  Scenario: The Account maps back to the Card as the Board names it
    Given the Engineer Account card-dendral-platform-716
    When Conductor reads the Card of the Account
    Then the Card is Dendral-Platform#716
