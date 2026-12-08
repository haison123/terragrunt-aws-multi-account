# Pod Identity associations of app-prd (component: aws/_envcommon/eks/pod-identity.hcl).
# The same workloads in every environment: nothing differs here.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/pod-identity.hcl"
  expose = true
}
