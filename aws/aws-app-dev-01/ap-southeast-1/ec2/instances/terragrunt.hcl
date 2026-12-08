# EC2 instances of aws-app-dev-01 (component: aws/_envcommon/ec2/instances.hcl).

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/ec2/instances.hcl"
  expose = true
}
