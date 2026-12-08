# VPC of aws-app-dev-01 (component: aws/_envcommon/vpc/vpc.hcl).

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/vpc/vpc.hcl"
  expose = true
}

inputs = {
  cidr = "10.10.0.0/16" # IP plan: docs/aws-organization.md
}
