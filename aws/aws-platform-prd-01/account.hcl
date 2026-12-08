# AWS account aws-platform-prd-01, OU Infrastructure - shared services: CI runners, container registry, artifact buckets.
# Skeleton: the account is not created yet. root.hcl refuses every unit of an
# account whose account_id is empty - set it (and bootstrap the account, see
# bootstrap/README.md) before adding the first unit.
locals {
  account_name = "aws-platform-prd-01"
  account_id   = ""
  ou           = "Infrastructure"
  env          = "prd"
}
