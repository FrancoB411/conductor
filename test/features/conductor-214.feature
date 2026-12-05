Feature: A newer commit replaces a running Deploy
  As the Owner
  So that Conductor goes live on the newest master
  I want a running Deploy of an older commit to stop when master moves

  Scenario: Master moves during a build
    Given a Deploy that builds commit A in the standby copy
    When master moves to commit B before the smoke test ends
    Then Conductor stops the Deploy of A, keeps the working copy, and starts a Deploy of B

  Scenario: Master moves after the hand-over starts
    Given a Deploy of commit A whose hand-over has started
    When master moves to commit B
    Then the hand-over of A ends, and a Deploy of B follows
