# AWS account aws-backup-shared-01, OU Security - central AWS Backup vaults (cross-account copies, vault lock).
# Skeleton: the account is not created yet. root.hcl refuses every unit of an
# account whose account_id is empty - set it (and bootstrap the account, see
# bootstrap/README.md) before adding the first unit.
locals {
  account_name = "aws-backup-shared-01"
  account_id   = ""
  ou           = "Security"
  env          = "shared"
}
