# VPC of aws-app-prd-01 (component: aws/_envcommon/vpc/vpc.hcl).
# Production: one NAT gateway per AZ (a zone outage keeps egress up), flow
# logs kept longer.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/vpc/vpc.hcl"
  expose = true
}

inputs = {
  cidr                    = "10.20.0.0/16" # IP plan: docs/aws-organization.md
  nat_gateway             = "per_az"
  flow_log_retention_days = 90
}
