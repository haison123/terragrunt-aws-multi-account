# AWS account aws-management-shared-01 - the AWS Organizations management
# account (organisation root). It holds what only the management account can
# hold - Organizations policies, IAM Identity Center, consolidated billing -
# and never a workload: allowed_services makes root.hcl refuse any other
# service folder here (a VPC, an EKS cluster, ... belong in a workload account).
locals {
  account_name = "aws-management-shared-01"
  account_id   = "999999999999" # placeholder - the real account id
  ou           = "Root"
  env          = "shared"

  allowed_services = ["organizations", "sso", "budgets"]

  # Organisation ids the policies attach to (placeholders).
  organization_root_id = "r-exmp"
  organizational_units = {
    security       = "ou-exmp-11111111"
    infrastructure = "ou-exmp-22222222"
    workloads      = "ou-exmp-33333333"
    sandbox        = "ou-exmp-44444444"
  }

  tags = {
    Owner      = "platform-team"
    CostCenter = "organization"
  }
}
