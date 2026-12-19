Feature: A logged-out Engineer is seen and restarted
  As the Owner
  So that no Card waits for hours on a lost login with no alert
  I want Conductor to act on the login events, not on a timer

  Scenario: The login file changes
    Given two Engineers run
    When Conductor's Claude login file changes
    Then Conductor writes the login into the home of each running Engineer once

  Scenario: An Engineer's turn ends on a login error
    Given an Engineer works on card A
    When its session sends StopFailure with error authentication_failed
    Then card A gets the Stop logged-out, and its pill shows "Logged out"
    And Conductor writes the login and restarts the Engineer of card A once

  Scenario: The restart works
    Given card A has the Stop logged-out, and Conductor restarted its Engineer
    When the Engineer sends UserPromptSubmit
    Then the Stop logged-out ends

  Scenario: The login itself is out of date
    Given Conductor restarted the Engineer of card A
    When its session sends StopFailure with error authentication_failed again
    Then Conductor does not restart it again, and the TechLead's to-do list shows card A as "logged out"

  Scenario: No timer
    Given Conductor runs
    When 5 minutes pass and the login file does not change
    Then Conductor writes no login
