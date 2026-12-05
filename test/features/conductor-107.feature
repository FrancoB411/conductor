Feature: Each Engineer is its own Linux user
  As the Owner
  So that an Engineer acts only as its own Card, and the kernel proves it
  I want each Card's Engineer to run as its own Linux user

  Scenario: An Engineer cannot read another Card's token
    Given the Engineers of Card A and Card B
    When the Engineer of Card A reads the token file of Card B
    Then the kernel refuses the read

  Scenario: The kernel proof names the Card
    Given the Engineer of Card A sends a Query with the token of Card B
    When the Authenticator checks it
    Then the API answers 401, because the Linux user names Card A

  Scenario: No Engineer can sign a token
    Given an Engineer
    When it looks for the secret that signs tokens
    Then it finds none it can read
