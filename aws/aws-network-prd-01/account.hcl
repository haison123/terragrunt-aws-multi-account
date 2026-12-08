# AWS account aws-network-prd-01, OU Infrastructure - network hub of production: Transit Gateway, egress / inspection VPC, Route 53 Resolver.
# Skeleton: the account is not created yet. root.hcl refuses every unit of an
# account whose account_id is empty - set it (and bootstrap the account, see
# bootstrap/README.md) before adding the first unit.
locals {
  account_name = "aws-network-prd-01"
  account_id   = ""
  ou           = "Infrastructure"
  env          = "prd"
}
