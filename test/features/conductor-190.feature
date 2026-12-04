Feature: make start runs the release's migrate step
  As the Owner
  So that Conductor starts as a release with no hand fix
  I want make start to run a step whose program is a path in the run copy

  Scenario: The migrate step of the release runs from the run copy
    Given a run copy whose migrate step is a program path relative to the run copy
    When the start migrates the run copy
    Then the migration runs and the start goes on
