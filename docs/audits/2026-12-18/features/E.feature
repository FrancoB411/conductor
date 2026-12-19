# Group E of the audit of 2026-12-18: the Sensors, the Engineers and the AI sessions.
# Evidence paths are relative to conductor master bcfea85b, unless a line says otherwise.
# Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: Each Sensor gives one true Fact for each input
  As the Owner
  So that Conductor counts only my own time and sees each stuck Engineer
  I want each Sensor to name the true sender of each input, and to report each stuck session

  # SM ci-running and owner-decision; lib/conductor/inputs/sensors/engineer_state.ex:73-80
  @E1 @conductor-524
  Scenario: The Engineer's own timer is no Owner prompt
    Given the Engineer of Card A set a timer that wakes its session
    When the AI Coding Tool types the prompt of the timer into the session of Card A
    Then the EngineerState Sensor records the Engineer as the sender of the prompt

  # AC F7; lib/conductor/inputs/api/hook_route.ex:105-106
  @E3 @conductor-524
  Scenario: Conductor's to-do text gets no Owner scope
    Given TellTechLead types the to-do list into the session of the TechLead
    When the API receives the hook of that prompt
    Then the EngineerState Sensor records Conductor as the sender
    And the API records no grant of the Owner

  # N ~5:50 PM EST; lib/conductor/core/stops.ex:173
  @E7 @conductor-564
  Scenario: A logged-out Engineer gets a Stop
    Given the AI Coding Tool of Card A says "Claude Code needs to sign in again"
    When the EngineerState Sensor reads the session of Card A
    Then the StateKeeper opens a logged-out Stop for Card A

  # N 11:55 PM EST, Dendral-Platform#908; no path given
  @E8 @conductor-564
  Scenario: A silent Engineer after a Fresh Start gets a Stop
    Given Conductor ran FreshStart on the Engineer of Card A
    When the AI Coding Tool asks the Engineer of Card A to sign in again
    Then the StateKeeper opens a logged-out Stop for Card A

  # Overnight O, conductor#522; no path given
  @E12
  Scenario: The Engineer's Read-back edit keeps every section of the Card
    Given the Card text of Card A holds 14 sections
    When the Engineer of Card A writes its Read-back into the Card text
    Then the Card text of Card A holds the same 14 sections

  # Fresh scan B8, C6; lib/conductor/adapters/git_host/gitea.ex:1153
  @E9 @conductor-588
  Scenario: A GitHost error holds no Command for long
    Given the GitHost answers a branch update with a 5xx error
    When ObanUniqueJob runs UpdateBranch for Card A
    Then ObanUniqueJob schedules a new try of UpdateBranch
    And the GitHost Adapter holds the job for no more than 10 seconds

# Code/technical: these claims name the shape of the code, and no person sees a harm.
# E2 (AC F7; inputs/sensors/engineer_state.ex:73-80; transcript.ex:158; hook_route.ex:105-106; conductor#524): three rules name who sent a prompt.
#   Test: an architecture test fails when a module other than EngineerState names a sender.
# E6 (AC inputs; lib/conductor/inputs/session_start.ex:107; conductor#588): the session-start hook reads the GitHost.
#   Workflow 2026-12-19: does not fit conductor#588; its Out of Scope names a new Card. Test: an architecture test fails when session_start.ex calls GitHost.
# E10 (fresh scan B9; lib/conductor/runtime/state_keeper.ex:123-124; conductor#588): a webhook Card waits for the next Poller pass for its Build order.
#   Workflow 2026-12-19: deferred; no webhook reaches Conductor until Dendral-Platform#742. No test yet.
# E11 (fresh scan C1-C3; config/config.exs:53; conductor#588): the Pollers read every 10 s, while hooks and webhooks give each change.
#   Workflow 2026-12-19: deferred, as E10. No test yet.
