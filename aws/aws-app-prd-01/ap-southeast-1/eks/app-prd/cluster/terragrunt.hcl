# Control plane of app-prd (component: aws/_envcommon/eks/cluster.hcl). Name and
# version: ../cluster.hcl. Production: deletion protection, all control plane
# logs kept 90 days.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/cluster.hcl"
  expose = true
}

inputs = {
  deletion_protection = true
  enabled_log_types   = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  log_retention_days  = 90
}
