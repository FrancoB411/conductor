# The scenarios of dendral/conductor#55, run by conductor_55_test.exs.
# Scenario 2 (the first line of the communication style guide) runs in dendral/guides: scripts/test-guides.sh, on each
# pull request there. The guide lives there, and this repo keeps no copy of it.
# @agents_md: the Owner writes AGENTS.md himself (conductor#55, comment 45387). These scenarios run once he pastes the
# new AGENTS.md of the pull request description; until then test/test_helper.exs excludes them.
Feature: The reusable guides live in one shared guides repo
  As the Owner
  So that I change each reusable guide in one place
  I want one shared guides repo, and each repo pointing to it

  Scenario: One change reaches every repo
    Given the shared guides repo
    When the Owner changes a reusable guide there
    Then each repo that points to the shared repo reads the new text

  @agents_md
  Scenario: An Engineer understands what it is doing, why, and how
    Given an Engineer that starts in a repo with a Card
    When it reads AGENTS.md
    Then it finds what it is doing: its Card
    And it finds why: the Owner's goals and values
    And it finds how: the guides, with the details of the workflows, testing and communication

  @agents_md
  Scenario: The TechLead understands what it is doing, why, and how
    Given the TechLead that starts in a repo
    When it reads AGENTS.md
    Then it finds what it is doing: its first prompt
    And it finds why: the Owner's goals and values
    And it finds how: the guides, with the details of the workflows, testing and communication

  @agents_md
  Scenario: An agent puts a new piece of information in the one guide where it belongs
    Given an agent with a new piece of information
    When it reads AGENTS.md
    Then it can tell if the information is general, true for every task and project, or specific to this project
    And it puts general information in the matching shared guide
    And it puts project-specific information in the matching guide of the repo
    And the information is written in that one guide only, so the knowledge is not duplicated
