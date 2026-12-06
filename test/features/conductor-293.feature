Feature: The developer sees the root step of the boot start and can turn it off
  As a developer who runs Conductor
  So that the boot start works, or stays off when I do not want it
  I want make start to name the root step, and one command to turn the boot start off

  Scenario: make start names the root step when lingering is off
    Given the user's lingering is off
    When the developer runs make start
    Then it prints the step sudo loginctl enable-linger with the user's name, and no secret

  Scenario: The boot start stays off
    Given the developer ran make boot-off
    When the developer runs make start
    Then the unit is not installed, and make start says the boot start is off

  Scenario: The boot start comes back on
    Given the developer ran make boot-off
    When the developer runs make boot-on
    Then the unit is installed and enabled again
