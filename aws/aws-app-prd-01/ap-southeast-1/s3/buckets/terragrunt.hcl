# S3 buckets of aws-app-prd-01 (component: aws/_envcommon/s3/buckets.hcl).

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/s3/buckets.hcl"
  expose = true
}
