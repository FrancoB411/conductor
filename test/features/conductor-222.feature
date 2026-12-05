Feature: A classifier refusal of a named command reaches the TechLead
  As the Owner
  So that an approved deliverable never stops a Card in silence
  I want a refusal that Conductor cannot lift to become a Wait for the TechLead

  Scenario: A refusal that Conductor cannot lift becomes a Wait
    Given a Card whose spec names a package to install
    When the AI Coding Tool refuses the install command
    Then Conductor records one Wait for the TechLead that quotes the refusal and the Card's line that names the package
