# Group D of the audit of 2026-12-18: the Displays and the Performance measures.
# Evidence paths are relative to conductor master bcfea85b, unless a line says otherwise.
# Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: The Progress page shows true Performance measures of today
  As the Owner
  So that I see how fast and how reliably Conductor works while I can still act
  I want each Display to read through the API, and each Performance measure to count real data

  # AC (Owner decision 4); guides/architecture/boundary.md:55
  @D2 @conductor-561
  Scenario: The build fails on a page that names the StateKeeper
    Given an Engineer writes a page that calls the StateKeeper
    When CI runs the tests of the pull request
    Then CI fails and names the page

  # N ~10:15 PM EST; lib/conductor/core/measures.ex:90
  @D3 @conductor-581
  Scenario: The Progress page shows today's measures
    Given the GitHost merged the pull requests of Cards A and B at 9:20 today
    When the Owner opens the Progress page at 10:00
    Then "Cards merged per hour" shows 2 at 9 AM

  # N; lib/conductor/core/measures.ex:212
  @D4 @conductor-581
  Scenario: A red master after a merge counts as a failed change
    Given the GitHost merged Cards A and B today
    And CI gave a red status on the merge commit of Card A on master
    When the Owner opens the Progress page
    Then "Change failure rate" shows 50%

  # N; lib/conductor/core/measures.ex:220
  @D5 @conductor-581
  Scenario: The Progress page shows no time to restore
    When the Owner opens the Progress page
    Then the Progress page shows no measure "time to restore"

  # N; no path given
  @D6 @conductor-581
  Scenario: The Progress page shows no measure that is always zero
    When the Owner opens the Progress page
    Then the Progress page shows no measure "Owner moves" and no measure "Owner merges"

# Code/technical: these claims name the shape of the code, and no person sees a harm.
# D1 (AC F11; lib/conductor_web/live/controls_live.ex:55, :29; conductor#535): the Controls page calls the StateKeeper and PubSub directly.
#   Test: the boundary test of conductor#561 fails when a page names the StateKeeper.
# D7 (fresh scan C4; config/config.exs:56; no Card): a Poller runs the Measures Sensor every 10 minutes for a period that is due once.
#   Card conductor#581 keeps the 10-minute pass on purpose, because each pass now reads today. Test: none; the TechLead closes D7 with conductor#581.
