Feature: Dendral-Platform Cards run on Conductor
  As the Owner
  So that platform work gets Conductor's reliability
  I want a Dendral-Platform Card to move from Draft to merged with no harness step

  Scenario: A reversible platform Card merges with no harness step
    Given a reversible Dendral-Platform Card on the Conductor Board
    When the Owner moves it into Build, and its checks pass
    Then Conductor merges its pull request, and no harness gate check is required

  Scenario: An Irreversible platform Card waits for the Owner's merge
    Given a Dendral-Platform Card with the Irreversible label
    When its checks pass
    Then Conductor does not merge it, and the Owner merges it

  Scenario: terraform apply stays the Owner's
    Given an Engineer of a Dendral-Platform Card that changes a Terraform module
    When the Engineer needs a terraform apply
    Then the Engineer shows the Owner the full plan and does not apply without the Owner's go-ahead

  Scenario: The harness board retires for Dendral-Platform
    Given every open Dendral-Platform Card is on the Conductor Board
    When the Owner looks at the harness Cards board
    Then it holds no open Dendral-Platform Card, and the harness acts on none
