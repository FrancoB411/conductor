Feature: Each change of the Progress page moves into place
  As the Owner
  So that I see what changed on the Progress page without a search
  I want each change to move once, from its event, in the motion of the approved mockup

  @e2e
  Scenario: A new Lane card is just there, and the cards in front make room
    Given the Engineers panel shows the Lane cards of A and B, with B on top
    When Conductor starts C's Engineer and the page loads its snapshot again
    Then C's Lane card shows at its place at once, with no slide and no flash
    And each card in front of it slides down in 520 ms on cubic-bezier(.42,0,.58,1)

  @e2e
  Scenario: A merged Lane card is covered, then removed
    Given the Engineers panel shows the Lane cards of A, B and C, with C on top
    When Gitea merges B's pull request and the page loads its snapshot again
    Then B's Lane card stays under the other cards, with no fade
    And each card in front of it slides up over it in 520 ms on the same curve
    And the page removes B's Lane card after every slide ends, and no card moves after that

  @e2e
  Scenario: A press glides the card to the top
    Given the Engineers panel shows the Lane cards of A and B, with B on top
    When the Owner presses A's strip
    Then A's Lane card glides to the top in 380 ms, and the cards and panels below it glide too

  @e2e
  Scenario: The times roll digit by digit
    Given A's Lane card shows the time "4h 59m"
    When a Clock Fact comes and the page loads its snapshot again
    Then each changed digit of the time and of the ETA rolls up in 320 ms, and each other digit stays still

  @e2e
  Scenario: A new Delay glows once
    Given the Owner's to-do list shows one Delay
    When B's Stop becomes a Delay and the page loads its snapshot again
    Then B's new row and B's Lane card glow once in 1600 ms
    And the row that was there does not glow, and no row glows when the page loads

  @e2e
  Scenario: A milestone drawer rolls open and rolls up
    Given the Milestones panel shows two closed drawers
    When the Owner presses the head of the first drawer
    Then its graph rolls down in 360 ms, and the drawer and panel below it glide down in step
    When the Owner presses the head again
    Then the graph rolls up in 360 ms on the mirrored curve, and the drawer closes when the roll ends

  @e2e
  Scenario: The tray link arrives at an open drawer
    Given the drawer of the top card's milestone is closed and out of view
    When the Owner presses the tray link
    Then the drawer rolls open while the page scrolls smoothly to it
    And the top card's Graph card gets one outline after the roll and the scroll end

  Scenario: The Graph cards show their state
    Given a milestone with a closed Card, an open Card in Draft, an open Card in Build with no Engineer, and a running Card
    When the Owner opens its drawer
    Then the closed Card is Done: a solid dim outline
    And the Draft Card has a dotted outline of 3 px dashes and 5 px gaps, with a solid pill
    And the Card in Build is Pending: a solid outline in the text color
    And the running Card is Live: a green outline

  @e2e
  Scenario: Reduced motion shows each change at once
    Given the browser asks for reduced motion
    When each change above happens
    Then nothing slides, rolls, glides or glows, and the page shows the new state at once
