Feature: A new Command is one new file
  As the Engineer
  So that Cards that add Commands run in parallel with no conflict on a shared list
  I want Conductor to find each Command's name and module when it compiles

  Scenario: A new Command edits no shared list
    Given the Command modules in lib/conductor/commands/
    When the architecture check reads the shared Command files
    Then no shared file names a Command name or a Command module by hand

  Scenario: A Command module with no name fails the build
    Given a Command module that does not declare its name
    When the Engineer compiles Conductor
    Then the build fails and names the module

  Scenario: A Command name with no module fails the build
    Given the CommandPicker picks a Command name that no Command module declares
    When the Engineer compiles Conductor
    Then the build fails and names the Command name

  Scenario: Each existing Command still runs
    Given the 13 Commands of today
    When the full test suite and the laws run
    Then each test passes, and ObanUniqueJob runs each Command with the same params as before
