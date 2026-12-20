Feature: Each module reads the Board columns from one list
  As the TechLead
  So that a change of the Board columns changes one place
  I want each module to read its columns from the CommandPicker's column list

  Scenario: The live columns come from the one list
    Given the CommandPicker's column list
    When the Board Sensor, the Authenticator and the Progress page read the columns where an Engineer works
    Then each gets Build and Review, in that order

  Scenario: The Board columns of the dependency tray come from the one list
    Given the CommandPicker's column list
    When the DependencyReader reads the open Cards of the Board
    Then it reads Draft, Build and Review

  Scenario: A move to the next column names its Transition
    Given a Card that Conductor moves from Build to Review
    When the EventBus writes the Reason of the move
    Then the Reason says "each Check of BuildToReview passed"
