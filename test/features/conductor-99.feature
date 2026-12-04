Feature: Each repo names its own locked files
  As the Owner
  So that a Card changes a protected file of any repo only with my approval
  I want each repo of the Board to have its own list of locked files

  Scenario: A repo with its own list
    Given the config gives repo A the locked file "X.md"
    When a Card of repo A changes "X.md" after the Owner's move
    Then Conductor writes the change comment of conductor#84

  Scenario: A repo with no list uses the app template's list
    Given the config gives repo B no list
    When a Card of repo B changes "AGENTS.md" after the Owner's move
    Then Conductor writes the change comment of conductor#84
