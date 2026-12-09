# The scenarios of dendral/conductor#398, run by conductor_398_test.exs.
Feature: GitHub shows only master
  As the Owner
  So that the public GitHub repo holds only merged work that passed the history scan
  I want CI to push each new master to GitHub, and no other branch

  Scenario: A merge to master
    Given a new commit on master of dendral/conductor
    When the history scan of that push passes
    Then CI pushes that master to master of FrancoB411/conductor
    And CI deletes each other branch of FrancoB411/conductor

  Scenario: The history scan fails
    Given a new commit on master whose history scan finds a secret
    When CI runs
    Then CI pushes nothing to GitHub

  Scenario: An Engineer pushes a branch
    Given an Engineer pushes a branch of a Card
    When CI runs
    Then GitHub does not get that branch

  Scenario: GitHub refuses the push
    Given a master on GitHub that the new master does not contain
    When CI publishes master
    Then the job fails and names the refused push
    And CI deletes no branch of GitHub
