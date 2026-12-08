# AWS account aws-network-nonprd-01, OU Infrastructure - network hub of the non-production accounts.
# Skeleton: the account is not created yet. root.hcl refuses every unit of an
# account whose account_id is empty - set it (and bootstrap the account, see
# bootstrap/README.md) before adding the first unit.
locals {
  account_name = "aws-network-nonprd-01"
  account_id   = ""
  ou           = "Infrastructure"
  env          = "nonprd"
}
