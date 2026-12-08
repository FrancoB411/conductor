Feature: The Owner grants with a line that starts with the grant
  As the Owner
  So that a grant I write from the phone is never lost
  I want a line that starts with a grant to grant, whatever words follow it

  Scenario: Extra words after a move grant
    Given the Owner writes "move conductor#81 into Build, next" in the TechLead chat
    When the TechLead calls move_into_build for conductor#81
    Then Conductor moves the Card into Build

  Scenario: A grant in the middle of a line grants nothing
    Given the Owner writes "do not move conductor#81 into Build"
    When the TechLead calls move_into_build for conductor#81
    Then Conductor refuses it and names the line for the Owner to write
