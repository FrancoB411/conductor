# The scenarios of dendral/conductor#12, run by conductor_12_test.exs.
Feature: Every Command and Query takes a Scope and asks the Authorizer
  As the owner
  So that every action in Conductor is checked against one policy that says who may do what
  I want a Scope on every Command and Query, an Authorizer that denies by default, and a build that fails on a Command or Query with no Scope

  Scenario: A Scope holds the Account and its Role
    Given the Account dendral-tech-lead with the Role TechLead
    When Conductor builds its Scope
    Then the Scope holds the Account and the Role

  Scenario: The CommandPicker acts with the system Scope
    Given no Account
    When Conductor builds the system Scope
    Then the Scope has the Role system and no Account

  Scenario: The Authorizer denies an action that no rule allows
    Given any Scope and an action that no rule of the policy allows for its Role
    When the action asks the Authorizer
    Then the Authorizer answers unauthorized

  Scenario: The Owner may do every action
    Given the Owner's Scope and any action of the policy
    When the action asks the Authorizer
    Then the Authorizer answers ok

  Scenario: A Command or Query with no Scope fails the build
    Given a public function of a Command or Query module whose first argument is not a %Conductor.Scope{}
    When the Engineer runs mix credo --strict
    Then Credo fails and names the module, the function and the line

  Scenario: The decision is recorded
    Given the conductor repo after this card
    When a reader opens docs/decisions/
    Then one record says why every Command and Query takes a Scope and asks a LetMe policy, with the alternatives it weighed
