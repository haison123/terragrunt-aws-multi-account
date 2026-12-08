# L4 component: the VPC of a workload account (modules/vpc). Everything here
# is the same in every account; the unit sets what differs - its CIDR from the
# IP plan (docs/aws-organization.md) and, in production, the NAT layout.
locals {
  account = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  region  = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals
}

terraform {
  source = "${get_repo_root()}/modules//vpc"
}

inputs = {
  name = "${local.account.name_prefix}-vpc"
  azs  = local.region.azs

  nat_gateway             = "single"
  enable_flow_log         = true
  flow_log_retention_days = 30
}
