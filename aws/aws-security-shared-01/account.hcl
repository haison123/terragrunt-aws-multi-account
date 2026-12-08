# AWS account aws-security-shared-01, OU Security - security tooling: GuardDuty, Security Hub, IAM Access Analyzer delegated admin.
# Skeleton: the account is not created yet. root.hcl refuses every unit of an
# account whose account_id is empty - set it (and bootstrap the account, see
# bootstrap/README.md) before adding the first unit.
locals {
  account_name = "aws-security-shared-01"
  account_id   = ""
  ou           = "Security"
  env          = "shared"
}
