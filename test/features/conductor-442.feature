Feature: The landing page states its promise in one short sentence

  Scenario: The heading reads the new sentence
    Given the landing page
    When a reader opens it
    Then a heading reads "Conductor helps your agents finish the job."
    And no page, README or design reads "finish the job the way you asked"
