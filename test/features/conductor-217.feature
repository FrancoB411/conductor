Feature: The guides name only what is built, with the Owner's names
  As the Owner
  So that an agent never looks for a module or a name that does not exist
  I want the guides to name built modules, the Clock as it runs, the goal names of goals.md and one name per card

  Scenario: No guide names a module that does not exist
    Given the guides on master
    When the guide test runs
    Then no guide names a Harness module, no guide has an "Under the Hood" section, and no guide says "Velocity"
