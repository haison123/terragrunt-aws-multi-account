# Control plane of app-dev (component: aws/_envcommon/eks/cluster.hcl). Name and
# version: ../cluster.hcl. Nothing differs from the component in dev.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/cluster.hcl"
  expose = true
}
