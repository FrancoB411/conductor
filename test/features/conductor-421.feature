Feature: The site image holds every file that the Docs read

  Scenario: The site builds
    Given master with LICENSE among the Docs extras
    When Coolify builds site/Dockerfile
    Then mix site.build succeeds and the site serves /docs/license.html

  Scenario: A missing extra fails CI
    Given a Docs extra in mix.exs that site/Dockerfile does not copy
    When CI runs
    Then a test fails and names the file
