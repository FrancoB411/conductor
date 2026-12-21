Feature: Oban's jobs table is bounded
  As the Owner
  So that the jobs table never grows with the age of Conductor
  I want the jobs of a Card removed when the Card is Done

  Scenario: The jobs of a Done Card go at its step into Done
    Given a Card with completed jobs
    When the Card's Walk gives Done
    Then the jobs table holds no job of that Card

  Scenario: An open Card keeps its start job
    Given a Card in Build whose start_engineer job completed
    When the remover runs
    Then the start_engineer job of that Card stays, and no second Engineer starts
