Feature: The build keeps the rules the guides name
  As the Owner
  So that a rule that the guides say is checked is checked
  I want each named check to run in CI

  Scenario: A Transition names a Check with no module
    Given a Transition module that lists a Check with no module
    When CI runs
    Then the parity test fails and names the Transition and the Check

  Scenario: A module sets the time outside the Clock
    Given a module other than the Clock Sensor that calls StateKeeper.update_time/1
    When Credo runs
    Then OnlyClockUpdatesTime fails and names the module and the line

  Scenario: A function takes a :now option
    Given a module that passes the time to a function as a :now option
    When Credo runs
    Then NoNowOption fails and names the module and the line

  Scenario: A module outside the Commands posts a marker comment
    Given a module that is not a Command and calls GitHost.add_comment/2
    When CI runs
    Then the marker posts test fails and names the module and the line

  Scenario: A new timer with no entry fails the build
    Given a module that adds Process.send_after with no entry in the timer scan
    When CI runs
    Then the timer scan fails and names the module, the function and the line
