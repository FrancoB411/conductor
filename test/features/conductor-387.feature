Feature: The landing page opens on the motion, or on its first frame
  As the Owner
  So that no still picture flashes before the motion
  I want the page to fade in on the motion, or on a still picture of its first frame when the motion cannot run

  @e2e
  Scenario: The motion runs
    Given a browser that runs the hero motion
    When the reader opens the landing page
    Then the wing mark shows until Inter and the first frame of the motion are ready
    And the page fades in with the motion already drawn
    And the browser never requests the still picture

  @e2e
  Scenario: The motion cannot run
    Given a browser with reduced motion, or where the motion fails to draw its first frame
    When the reader opens the landing page
    Then the page loads the still picture, a capture of the motion's first frame
    And the page fades in on that picture
    And the canvases stay hidden

  @e2e
  Scenario: The start page
    Given the start page, which shows the same scene (start_live.ex:59)
    When the reader opens it
    Then it shows the wing mark until Inter and the chosen hero are ready, and fades in as the landing page does
    And it follows the same two scenarios
