Feature: A Deploy uses the settings of the commit it deploys
  As the Owner
  So that a merged change to config reaches the very next Deploy
  I want each new copy to start with its own release settings

  Scenario: A config change reaches the next Deploy
    Given Blue runs and a merged commit changes a build step in config
    When Conductor deploys that commit to Green
    Then Green's build steps and server use Green's own config
    And no RELEASE_ variable of Blue reaches Green's build steps or server
