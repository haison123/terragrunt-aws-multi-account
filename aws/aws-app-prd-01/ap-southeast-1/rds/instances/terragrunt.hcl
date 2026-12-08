# RDS instances of aws-app-prd-01 (component: aws/_envcommon/rds/instances.hcl).
# Production: Multi-AZ, bigger instance and storage, 30 days of backups.

include "root" {
  path   = find_in_parent_folders("root.hcl")
  expose = true
}

include "envcommon" {
  path   = "${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/rds/instances.hcl"
  expose = true
}

inputs = {
  defaults = merge(include.envcommon.locals.defaults, {
    instance_class               = "db.m7g.large"
    allocated_storage            = 100
    max_allocated_storage        = 500
    multi_az                     = true
    backup_retention_period      = 30
    performance_insights_enabled = true
  })
}
