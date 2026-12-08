# Security groups of aws-app-dev-01 (component: aws/_envcommon/vpc/security-groups.hcl).

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/vpc/security-groups.hcl"
  expose = true
}
