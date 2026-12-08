# RDS instances of aws-app-dev-01 (component: aws/_envcommon/rds/instances.hcl).
# Dev: no deletion protection, no final snapshot, one day of backups.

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
    deletion_protection     = false
    skip_final_snapshot     = true
    backup_retention_period = 1
  })
}
