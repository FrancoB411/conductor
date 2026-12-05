Feature: Oban's jobs table is bounded
  As the Owner
  So that the jobs table never grows with the age of Conductor
  I want the jobs of a Card removed when the Card is Done

  Scenario: The jobs of a Done Card go with its row
    Given a Card with completed jobs
    When the Card's Walk gives Done and the StateKeeper deletes its card_states row
    Then the jobs table holds no job of that Card that ran before Done

  Scenario: An open Card keeps its start job
    Given a Card in Build whose start_engineer job completed
    When the remover runs
    Then the start_engineer job of that Card stays, and no second Engineer starts
