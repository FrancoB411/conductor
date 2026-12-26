Feature: CI jobs start from a ready image
  As the Owner
  So that each push waits on its tests, not on package installs
  I want each CI job to run in one image that the Dockerfile defines

  Scenario: A push with an unchanged Dockerfile
    Given the runner's Docker holds the CI image of the current Dockerfile
    When the Engineer pushes a commit to a pull request
    Then the image job builds nothing, and no job runs apt-get

  Scenario: A pull request changes the Dockerfile
    Given a pull request that changes the Elixir version in the Dockerfile
    When CI runs on it
    Then the image job builds a new image, and each job runs the new Elixir

  Scenario: The image build fails
    Given a Dockerfile whose ci stage does not build
    When CI runs
    Then the image job and each job that needs its image fail, each by its own name
