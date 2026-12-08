# L4 component: the S3 buckets of a workload account (modules/s3-buckets).
# Bucket names are global: <org>-<workload>-<env>-<key> (example-app-dev-assets).
locals {
  common  = read_terragrunt_config(find_in_parent_folders("common.hcl")).locals
  account = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
}

terraform {
  source = "${get_repo_root()}/modules//s3-buckets"
}

inputs = {
  name_prefix = "${local.common.org_name}-${local.account.name_prefix}"

  buckets = {
    assets = {}
    backups = {
      noncurrent_days        = 30
      intelligent_tiering_at = 30
    }
  }
}
