# IAM roles of aws-app-prd-01 - same as every account (aws/_envcommon/iam/roles.hcl).

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/iam/roles.hcl"
  expose = true
}
