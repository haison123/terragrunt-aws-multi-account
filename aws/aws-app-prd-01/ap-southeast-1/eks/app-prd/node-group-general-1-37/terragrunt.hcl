# Node group general-1-37 of app-prd (component: aws/_envcommon/eks/node-group.hcl):
# name and Kubernetes version (1.37) from this folder's name. Production:
# on-demand, three nodes minimum (one per AZ).

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/node-group.hcl"
  expose = true
}

inputs = {
  instance_types = ["m6i.large"]
  min_size       = 3
  desired_size   = 3
  max_size       = 9
}
