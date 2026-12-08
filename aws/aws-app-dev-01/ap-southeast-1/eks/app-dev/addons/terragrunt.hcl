# Add-ons of app-dev that run on nodes (component: aws/_envcommon/eks/addons.hcl),
# applied after its node groups.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/addons.hcl"
  expose = true
}
