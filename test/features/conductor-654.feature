Feature: A Card whose Engineer died gets its Engineer back
  As the Owner
  So that a reboot or a crash brings every Engineer back with no human step
  I want Conductor to start the Engineer of a Card again when its session ended while the work goes on

  Scenario: The workstation reboots while Engineers run
    Given three Cards in Build whose Engineers ran before a reboot
    And the Engineer limit is 6
    When Conductor starts after the reboot
    Then Conductor starts the Engineer of each of the three Cards again, in its own clone
    And the TechLead sends no restart_engineer

  Scenario: The limit is full when an Engineer dies
    Given the Engineer limit is 2 and two other Engineers run
    And the Engineer of a Card in Build died
    When the Poller runs its next pass
    Then the Card waits in the Build queue at its Board place
    And Conductor starts its Engineer again when an Engineer ends

  Scenario: An Engineer dies again and again
    Given the Engineer of a Card died 3 times within 30 minutes after each start
    When its session ends again
    Then Conductor does not start it again
    And the TechLead's to-do list shows the Card as "Engineer keeps dying"

  Scenario: A Card whose work ended
    Given a Card in Done whose Engineer session ended
    When the Poller runs its next pass
    Then Conductor starts no Engineer for it
