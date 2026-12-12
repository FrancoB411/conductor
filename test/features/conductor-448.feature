Feature: A short name after the full name
  As the Owner
  So that I read each reply of the TechLead once
  I want the Stop hook to accept a short "card <n>" once the reply named that Card with its title

  Scenario: Full name, then short name
    Given a reply holds "card 447: The Owner grants the move" and later "To start card 447"
    When the Stop hook scans the reply
    Then it finds no card-title problem

  Scenario: Short name only
    Given a reply holds "card 447" and no full name of card 447
    When the Stop hook scans the reply
    Then it refuses the reply for card-title
