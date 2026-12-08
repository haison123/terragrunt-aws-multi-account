# AWS account aws-app-dev-01, OU Workloads/Dev - the "app" workload, dev.
# Layer 2: one account = one environment, so there is no env folder level:
# env, OU and tags of the account live here, and an account can move between
# OUs without its code moving.
locals {
  account_name = "aws-app-dev-01"
  account_id   = "111111111111" # placeholder - the real account id
  ou           = "Workloads/Dev"
  env          = "dev"

  # Resource names: <workload>-<env>-<what> (app-dev-vpc, app-dev-postgres, ...).
  workload    = "app"
  name_prefix = "app-dev"

  # Region of the workload: _global units read regional outputs (bucket ARNs,
  # ...) from it.
  primary_region = "ap-southeast-1"

  # IAM roles (SSO permission sets or federated roles) of people on the EKS
  # clusters of this account: admins are created with the cluster, next to
  # the apply role; developers get an access entry (eks/<cluster>/access-entries).
  cluster_admin_role_name     = "platform-admin"
  cluster_developer_role_name = "developer"

  tags = {
    Workload   = "app"
    Owner      = "platform-team"
    CostCenter = "app-dev"
  }
}
