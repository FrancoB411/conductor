Feature: Pages count days in the Owner's time zone

  Scenario: An evening in the Owner's zone is still today
    Given the Owner's zone is America/New_York and the time is 2026-12-10 00:25 UTC
    When the Owner opens the Progress page
    Then the burn-down's newest day is 2026-12-09

  Scenario: A daily Measure covers the Owner's day
    Given the time is 2026-12-10 06:00 UTC
    When Conductor counts the daily Measure that is due
    Then its period is 2026-12-09, from 2026-12-09 00:00 to 2026-12-10 00:00 in America/New_York

  Scenario: Summer time
    Given a day in July in America/New_York
    When Conductor counts that day
    Then the day starts at 04:00 UTC, not 05:00
