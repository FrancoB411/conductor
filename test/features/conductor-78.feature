Feature: Every message follows the communication style guide
  As the Owner
  So that I never correct how the TechLead, Conductor or an Engineer communicates
  I want every message to follow the communication style guide, from the first message

  Scenario: The TechLead's reply follows the guide
    Given a TechLead that has read the communication style guide
    When the TechLead replies to the Owner
    Then the reply keeps one topic, names each Card by number and title, and uses only terms of the ubiquitous language

  Scenario: Conductor records why it acts
    Given a Card that Conductor moves
    When the Owner reads the Card
    Then the Owner reads what Conductor did and why, in plain words

  Scenario: The Engineer's first prompt names the guides
    Given a Card in Build
    When Conductor starts the Engineer
    Then the first prompt tells the Engineer to follow the design guides and the communication style guide
