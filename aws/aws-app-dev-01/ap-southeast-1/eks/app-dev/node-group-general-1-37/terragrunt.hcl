# Node group general-1-37 of app-dev (component: aws/_envcommon/eks/node-group.hcl):
# name and Kubernetes version (1.37) from this folder's name.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/node-group.hcl"
  expose = true
}

inputs = {
  # Dev runs on Spot: two instance types, so one running out of capacity
  # does not stop the group.
  capacity_type  = "SPOT"
  instance_types = ["t3.large", "t3a.large"]
}
