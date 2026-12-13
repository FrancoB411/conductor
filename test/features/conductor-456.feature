Feature: The Engineers and CI share the workstation

  Scenario: An Engineer's runtime takes its share
    Given Conductor's config "schedulers per runtime" is 4
    When the Engineer runs mix test
    Then its BEAM runs with 4 schedulers and scheduler busy-wait off

  Scenario: A CI job's runtime takes its share
    Given the CI runner runs a job of pr-qa.yml
    When the job runs mix test
    Then its BEAM runs with 3 schedulers and scheduler busy-wait off

  @card_users
  Scenario: CI comes first
    Given six Engineers and four CI jobs keep the CPU busy
    When the kernel shares the CPU
    Then the CI user's slice has a CPU weight 4 times an Engineer's
