Feature: Short grants
  As the Owner
  So that one short word starts a Card that I already chose
  I want "yes" to grant the move that the TechLead offered, and "build <n>" to name a Card by its number

  Scenario: Yes to an offer
    Given the TechLead offered the move of conductor#446 with the Command offer_move
    When the Owner types "yes"
    Then the TechLead may move conductor#446 into Build once

  Scenario: Yes with no offer
    Given no offer is open
    When the Owner types "yes"
    Then Conductor grants nothing

  Scenario: A short form
    Given the Card conductor#446 exists
    When the Owner types "build 446"
    Then the TechLead may move conductor#446 into Build once

  Scenario: A short form that names two repos
    Given conductor#446 and Dendral-Platform#446 both exist
    When the Owner types "build 446"
    Then Conductor grants nothing and says which repo to name
