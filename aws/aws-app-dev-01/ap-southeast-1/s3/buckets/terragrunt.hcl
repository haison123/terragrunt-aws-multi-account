# S3 buckets of aws-app-dev-01 (component: aws/_envcommon/s3/buckets.hcl).
# Dev: buckets may be deleted with their content (environment rebuilds).

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/s3/buckets.hcl"
  expose = true
}

inputs = {
  defaults = {
    force_destroy = true
  }
}
