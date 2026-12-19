# Group G of the audit of 2026-12-18: the guides and the code review.
# Evidence paths are relative to the conductor repo, or to the guides repo when a line says "guides:".
# Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: The guides name only real parts, and the code review checks each rule
  As the Owner
  So that no Card adds a second code path and each reader trusts the guides
  I want each guide to name only real parts, and the code review to check each rule that a diff can break

  # SM owner-decision; guides/architecture/loop-and-state.md:13
  @G1 @conductor-529
  Scenario: The code review checks the reproducibility principle
    Given an Engineer pushes a change that keeps a Card record only in memory
    When Conductor runs the code review of the pull request
    Then the review gives a Fail row for the reproducibility principle

  # SM 12:47; guides/architecture/loop-and-state.md:111, :113
  @G2 @conductor-545 @conductor-500
  Scenario: A Card cannot rewrite a guide rule to fit its plan
    Given the TechLead writes a plan into Card A that rewrites a guide rule to allow the plan
    When Conductor runs the code review of the pull request of Card A
    Then the review gives a Fail row that names the changed rule

  # GS C6; lib/conductor/core/card_spec.ex:32-40
  @G3 @conductor-500
  Scenario: SpecValid stops a Card with no Reuse line
    Given the TechLead files Card A with no Audit and no Reuse line
    When Conductor runs the Check SpecValid on Card A
    Then the Check SpecValid gives Fail

  # GS STALE; guides: card-writing-guide.md:24
  @G4 @guides-24
  Scenario: The card-writing guide names the sections that each validator checks
    When the TechLead reads the shared guide card-writing-guide.md
    Then the guide says that each repo's guide lists the sections that its validator requires

  # GS; the sections of all guides
  @G5 @conductor-529 @guides-26
  Scenario: Each section that a reviewer can judge from a diff has a review mark
    When the TechLead reads each guide section that the code review can check from a diff
    Then each such section ends with a "checked by review" mark

  # GS; conductor guides
  @G6 @conductor-529
  Scenario: A rule that a build check keeps names its check
    When the TechLead reads a guide rule that a build check keeps
    Then the rule names its check file with "kept by", not with a review mark

  # GS VAGUE; guides: communication-style-guide.md
  @G7 @guides-21
  Scenario: The communication guide gives a sentence limit
    When the TechLead reads the shared guide communication-style-guide.md
    Then the guide limits an instruction to 20 words and a description to 25 words

  # GS; guides: how-we-work.md, goals.md
  @G8 @guides-22
  Scenario: The order of work holds only rules for a diff
    When the TechLead reads the shared guide how-we-work.md section 1
    Then the section holds no process step

  # GS; guides/architecture/modules.md#purpose-and-goals
  @G9 @conductor-521
  Scenario: The purpose section of the modules guide holds only principles
    When Conductor runs the code review with the row of modules.md#purpose-and-goals
    Then the row holds no line of the list of parts

  # GS STALE group A; guides/architecture/loop-and-state.md#3 and more
  @G10 @conductor-522
  Scenario: The guides name only parts that exist
    When the TechLead reads Conductor's guides
    Then the guides name no TokenCounter Sensor, no config/rules.ex and no Coolify Adapter

  # GS STALE C1; guides/architecture/card-lifecycle.md:331, :373
  @G11 @conductor-522
  Scenario: The guide says that each Engineer end deletes the user
    When the TechLead reads guides/architecture/card-lifecycle.md
    Then the guide says that each end of an Engineer deletes its user

  # GS STALE C2, C3; guides: decision-log.md; how-we-work.md:101
  @G12 @guides-23
  Scenario: The shared guides name a decision record by its UTC time
    When the TechLead reads the shared guide decision-log.md and the shared guide how-we-work.md
    Then the guides name each decision record by its UTC time
    And the guides start a pull request with "Closes #<n>"

  # GS STALE C4; guides: how-we-work.md#6-messaging
  @G13 @guides-25
  Scenario: The messaging rule names no command that does not exist
    When the TechLead reads the shared guide how-we-work.md section 6
    Then the section names no message_owner command and no answer budget

  # GS STALE C5; guides: testing.md:70
  @G14 @guides-26
  Scenario: The testing guide asks for no ZOMBIES label that no test has
    When the TechLead reads the shared guide testing.md
    Then the guide does not say that every test names its cases with ZOMBIES labels

  # GS STALE group B; guides/architecture/ui-and-operations.md#5
  @G15 @conductor-532 @conductor-522
  Scenario: A permission outside the Authorizer fails the build
    Given an Engineer defines a permission outside the Authorizer
    When CI runs the tests of the pull request
    Then CI fails and names the permission

  # GS STALE; guides/architecture/ui-and-operations.md#5
  # Workflow 2026-12-19: left out of conductor#585; the audit gives it to conductor#532.
  @G16 @conductor-585
  Scenario: Each Card Event has a publisher test
    Given an Engineer adds a Card Event with no publisher test
    When CI runs the tests of the pull request
    Then CI fails and names the Event

  # Owner decision 1; the Markdown files of the repo
  @G17 @conductor-557 @conductor-505
  Scenario: Each Gitea link opens from any device
    When the Owner opens a Gitea link of a guide from the phone
    Then the link starts with https://git.dendral.net/

  # Punch item 10; the TechLead's replies
  @G18 @conductor-539 @conductor-540
  Scenario: The Stop hook refuses a long sentence
    Given the TechLead writes a reply with a prose sentence of 26 words
    When the TechLead ends the turn
    Then the Stop hook refuses the reply and names the sentence

  # Fresh scan D1; no guide rule
  @G19 @conductor-545 @conductor-591
  Scenario: The code review checks the order of sources
    Given an Engineer pushes a change that reads a Card from a saved copy before the GitHost
    When Conductor runs the code review of the pull request
    Then the review gives a Fail row for the order of sources

  # Fresh scan D2; guides/architecture/loop-and-state.md:110
  @G20 @conductor-545 @conductor-591
  Scenario: The loop guide names each table that holds a copy
    When the TechLead reads guides/architecture/loop-and-state.md
    Then the guide names the home of each table that the StateKeeper saves

  # Fresh scan D7; docs/decisions/0020-tell-engineer-on-red-ci.md; docs/decisions/0020-tool-policy.md
  @G24 @conductor-591
  Scenario: Each decision record has its own name
    When the TechLead lists docs/decisions/
    Then no two decision records share a number or a time

  # Overnight O; lib/conductor/core/reply_scan.ex:32-33
  @G25
  Scenario: The Stop hook counts no Card title in a link as prose
    Given the TechLead writes a reply with a link whose text is a Card title of 30 words
    When the TechLead ends the turn
    Then the Stop hook accepts the reply

# Code/technical: these claims name the shape of the guides, and no person sees a harm.
# G21 (fresh scan D3; guides/architecture/loop-and-state.md:12; conductor#591): "One Actor records all state" names two approval tests as its keepers.
#   Test: the guide-mark test fails when a "kept by" test does not test the rule of its section.
# G22 (fresh scan D4; guides/architecture/loop-and-state.md:13; conductor#591): the reproducibility principle has no "kept by".
#   Test: the guide-mark test fails when the section names no check; test/conductor/runtime/state_keeper_restart_test.exs exists.
# G23 (fresh scan D5; guides/architecture/loop-and-state.md:11; conductor#591): no mark or review row keeps "one code path per job".
#   Test: the guide-mark test fails when the section has no mark.
