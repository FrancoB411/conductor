Feature: Every prompt lives in one folder
  As the Owner
  So that I edit a prompt in one known place, and two prompt changes never touch the same file
  I want each prompt that Conductor sends to be one file in priv/prompts/

  Scenario: The Engineer gets its first prompt from the prompt file
    Given the file priv/prompts/engineer/first.md
    When Conductor starts the Engineer of a Card
    Then the Engineer's first prompt is the text of that file, with the Card filled in

  Scenario: A prompt with an unknown slot fails the tests
    Given a prompt file with a slot that the prompt module does not know
    When the tests run
    Then they fail and name the file and the slot

  Scenario: Prompt text in the code fails the tests
    Given a module in lib/ that holds the text of a prompt
    When the tests run
    Then they fail and name the module
