# Access entries of app-dev (component: aws/_envcommon/eks/access-entries.hcl).
# Deep merge: the inputs below are merged into the component's key by key,
# so the developers entry keeps its cluster-wide view and gains edit rights
# on the app namespace - in dev only.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path           = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/access-entries.hcl"
  expose         = true
  merge_strategy = "deep"
}

inputs = {
  access_entries = {
    developers = {
      policies = {
        edit-app = { policy = "AmazonEKSEditPolicy", namespaces = ["app"] }
      }
    }
  }
}
