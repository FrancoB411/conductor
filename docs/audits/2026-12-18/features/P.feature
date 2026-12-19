# Group P of the audit of 2026-12-18: the Dendral-Platform infrastructure.
# These claims belong to Dendral-Platform milestone 10 "Rebuild the server from backups", not to conductor milestone 12.
# Evidence paths are relative to Dendral-Platform master. Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: The Owner rebuilds the server from code and backups
  As the Owner
  So that I can rebuild the server with its data in one run
  I want Terragrunt and the dendral commands to create each part from code, and to restore each backup

  # TG; scripts/dendral-infra.sh:252, :211
  @P1 @Dendral-Platform-932
  Scenario: dendral infra applies every module
    When the Owner runs dendral infra apply --all
    Then each verify script runs in a module folder that OpenTofu set up
    And dendral infra ends the apply with no error

  # TG; scripts/dendral-infra.sh:189
  @P2 @Dendral-Platform-932
  Scenario: The verify scripts find their helpers
    When the Owner runs dendral infra apply on a module
    Then the verify script finds scripts/ssh-capture.sh

  # TG; no path given
  @P3 @Dendral-Platform-932
  Scenario: A good apply prints no FAIL line
    Given the Owner applied each module with no error
    When dendral infra runs check-backup and the drift checks
    Then the checks print no FAIL line

  # RB; dendral/cmd/backup.go:13
  @P4 @Dendral-Platform-934 @Dendral-Platform-937 @Dendral-Platform-221 @Dendral-Platform-908
  Scenario: restore-test covers every service with data
    When the Owner runs dendral backup restore-test for each service with a backup
    Then dendral restores the newest backup of each service into scratch, and the test passes

  # RB; the terraform modules
  @P5 @Dendral-Platform-933 @Dendral-Platform-939
  Scenario: Terraform creates the backup storage of Coolify
    Given the Owner has a new server with Coolify and no backup storage
    When the Owner runs dendral infra apply --all
    Then Terraform creates the backup storage, and no tfvars file holds its UUID

  # RB; no path given
  @P6 @Dendral-Platform-934
  Scenario: Coolify's database restores with its old APP_KEY
    When the Owner runs dendral backup restore-test coolify
    Then Coolify starts on the restored database with its old APP_KEY

  # RB; no path given
  @P7 @Dendral-Platform-935
  Scenario: A new machine reads every rebuild key
    Given the Owner uses a new machine with no keys
    When the Owner opens the vault copy in Google Drive
    Then the Owner reads every rebuild key

  # RB; no path given
  @P8 @Dendral-Platform-936 @Dendral-Platform-756
  Scenario: Terraform creates the deploy keys of the sites
    When the Owner runs dendral infra apply for altonatland and conductor-landing
    Then Terraform creates the deploy key of each site

  # RB; no path given
  @P9 @Dendral-Platform-832 @Dendral-Platform-679 @Dendral-Platform-894
  Scenario: The Owner creates the server from nothing with one runbook
    Given the Owner has no server
    When the Owner follows the runbook in terraform/README.md
    Then Terraform creates the server, Coolify and its R2 storage, and each service restores its data

  # RB; no path given; Owner step
  @P10
  Scenario: The altonatland state lives in R2
    When the Owner runs dendral infra plan for altonatland
    Then OpenTofu reads the altonatland state from R2
