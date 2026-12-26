Feature: The Owner sees why CI is slow
  As the Owner
  So that I decide about the number of CI places, or about new hardware, from facts
  I want the use of the machines and the wait for them beside the other measures

  Scenario: The CI places are full
    Given all four CI places were busy in the last hour and jobs waited 14 minutes for one
    When the Owner opens the Progress page
    Then the section Capacity shows "3.9 of 4" for the CI places
    And the wait for a CI place shows 14 minutes, in red

  Scenario: The CPU has room
    Given the CPU of the workstation was 71% busy in the last hour
    When the Owner opens the Progress page
    Then the CPU chart shows 71%, in green, with its budget

  Scenario: The store of the machine metrics does not answer
    Given VictoriaMetrics does not answer
    When the Owner opens the Progress page
    Then each chart that needs it shows "not measured"
    And the other charts of the page show their values

  Scenario: The server sends no metrics yet
    Given the store holds no sample of the server
    When the Owner opens the Progress page
    Then the two charts of the server show "not measured"
