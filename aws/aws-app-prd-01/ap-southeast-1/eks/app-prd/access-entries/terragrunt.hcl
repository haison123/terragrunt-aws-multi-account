# Access entries of app-prd (component: aws/_envcommon/eks/access-entries.hcl).
# Production grants exactly the component's entries: read-only for people.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/access-entries.hcl"
  expose = true
}
