# IAM roles of aws-app-dev-01. Nothing differs from the component
# (aws/_envcommon/iam/roles.hcl): the unit is only its two includes.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/iam/roles.hcl"
  expose = true
}
