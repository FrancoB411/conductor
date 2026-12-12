Feature: The Engineers and CI share the workstation

  Scenario: An Engineer's runtime takes its share
    Given Conductor's config "schedulers per runtime" is 4
    When the Engineer runs mix test
    Then its BEAM runs with 4 schedulers and scheduler busy-wait off

  Scenario: A CI job's runtime takes its share
    Given the CI runner runs a job of pr-qa.yml
    When the job runs mix test
    Then its BEAM runs with 3 schedulers and scheduler busy-wait off
