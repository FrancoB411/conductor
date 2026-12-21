Feature: Pages count days in the Owner's time zone

  Scenario: A daily Measure covers the Owner's day
    Given the time is 2026-12-10 06:00 UTC
    When Conductor counts the daily Measure that is due
    Then its period is 2026-12-09, from 2026-12-09 00:00 to 2026-12-10 00:00 in America/New_York

  Scenario: Summer time
    Given a day in July in America/New_York
    When Conductor counts that day
    Then the day starts at 04:00 UTC, not 05:00

  Scenario: The tray's hours read the Owner's clock
    Given the time is 2026-12-10 15:30 UTC
    When Conductor slices the last 24 hours into hours
    Then the first hour starts at 2026-12-09 11:00 in America/New_York, and the last at 2026-12-10 10:00
