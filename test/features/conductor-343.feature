Feature: The Owner reads times in the Owner's time zone
  As the Owner
  So that each time that Conductor writes for me matches my clock
  I want the Delay comment, its email and the to-do list to show times in the Owner's time zone

  Scenario: The Delay email shows Eastern time
    Given the owner time zone America/New_York
    And a Stop that began at 2026-12-08 02:30 UTC
    When Conductor saves its Delay
    Then the comment and the email say "since 2026-12-07 9:30 PM EST"

  Scenario: Summer time
    Given the owner time zone America/New_York
    And a Stop that began at 2026-07-01 13:00 UTC
    When Conductor saves its Delay
    Then the text says "since 2026-07-01 9:00 AM EDT"

  Scenario: The to-do list shows Eastern time
    Given the owner time zone America/New_York
    When the TechLead reads its to-do list at 2026-12-08 02:30 UTC
    Then the list says "2026-12-07 9:30 PM EST"
