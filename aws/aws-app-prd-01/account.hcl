# AWS account aws-app-prd-01, OU Workloads/Prd - the "app" workload, production.
# Same components as aws-app-dev-01 (aws/_envcommon/), its units only set what
# production does differently: sizes, Multi-AZ, deletion protection.
locals {
  account_name = "aws-app-prd-01"
  account_id   = "222222222222" # placeholder - the real account id
  ou           = "Workloads/Prd"
  env          = "prd"

  workload    = "app"
  name_prefix = "app-prd"

  # Region of the workload: _global units read regional outputs (bucket ARNs,
  # ...) from it.
  primary_region = "ap-southeast-1"

  cluster_admin_role_name     = "platform-admin"
  cluster_developer_role_name = "developer"

  tags = {
    Workload   = "app"
    Owner      = "platform-team"
    CostCenter = "app-prd"
  }
}
