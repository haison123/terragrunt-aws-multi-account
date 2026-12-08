# A collection of RDS instances (terraform-aws-modules/rds), one map entry
# each, with the guardrails of this organisation built in:
#   - storage encrypted, never publicly accessible
#   - master password generated and rotated by RDS in Secrets Manager
#     (manage_master_user_password): no password in code or state
#   - placed in the VPC's database subnet group (no subnet group per instance)
#   - deletion protection and a final snapshot by default (dev may opt out)

locals {
  d = var.defaults

  instances = {
    for k, v in var.instances : k => {
      db_name                         = v.db_name
      engine                          = coalesce(v.engine, local.d.engine)
      engine_version                  = coalesce(v.engine_version, local.d.engine_version)
      family                          = coalesce(v.family, local.d.family)
      major_engine_version            = coalesce(v.major_engine_version, local.d.major_engine_version)
      instance_class                  = coalesce(v.instance_class, local.d.instance_class)
      allocated_storage               = coalesce(v.allocated_storage, local.d.allocated_storage)
      max_allocated_storage           = coalesce(v.max_allocated_storage, local.d.max_allocated_storage)
      storage_type                    = coalesce(v.storage_type, local.d.storage_type)
      multi_az                        = coalesce(v.multi_az, local.d.multi_az)
      port                            = coalesce(v.port, local.d.port)
      username                        = coalesce(v.username, local.d.username)
      vpc_security_group_ids          = v.vpc_security_group_ids != null ? v.vpc_security_group_ids : var.vpc_security_group_ids
      backup_retention_period         = coalesce(v.backup_retention_period, local.d.backup_retention_period)
      backup_window                   = coalesce(v.backup_window, local.d.backup_window)
      maintenance_window              = coalesce(v.maintenance_window, local.d.maintenance_window)
      deletion_protection             = coalesce(v.deletion_protection, local.d.deletion_protection)
      skip_final_snapshot             = coalesce(v.skip_final_snapshot, local.d.skip_final_snapshot)
      apply_immediately               = coalesce(v.apply_immediately, local.d.apply_immediately)
      performance_insights_enabled    = coalesce(v.performance_insights_enabled, local.d.performance_insights_enabled)
      enabled_cloudwatch_logs_exports = v.enabled_cloudwatch_logs_exports != null ? v.enabled_cloudwatch_logs_exports : local.d.enabled_cloudwatch_logs_exports
      parameters                      = v.parameters != null ? v.parameters : local.d.parameters
      tags                            = merge(var.tags, v.tags)
    }
  }
}

module "db" {
  source  = "terraform-aws-modules/rds/aws"
  version = "7.2.2"

  for_each = local.instances

  identifier                     = "${var.name_prefix}-${each.key}"
  instance_use_identifier_prefix = false

  engine               = each.value.engine
  engine_version       = each.value.engine_version
  family               = each.value.family
  major_engine_version = each.value.major_engine_version
  instance_class       = each.value.instance_class

  allocated_storage     = each.value.allocated_storage
  max_allocated_storage = each.value.max_allocated_storage
  storage_type          = each.value.storage_type
  storage_encrypted     = true

  db_name                     = each.value.db_name
  username                    = each.value.username
  port                        = each.value.port
  manage_master_user_password = true

  multi_az               = each.value.multi_az
  db_subnet_group_name   = var.db_subnet_group_name
  create_db_subnet_group = false
  vpc_security_group_ids = each.value.vpc_security_group_ids
  publicly_accessible    = false

  # PostgreSQL has no option groups; MySQL / MariaDB get one per instance.
  create_db_option_group    = !startswith(each.value.engine, "postgres")
  create_db_parameter_group = true
  parameters                = each.value.parameters

  backup_retention_period = each.value.backup_retention_period
  backup_window           = each.value.backup_window
  maintenance_window      = each.value.maintenance_window
  copy_tags_to_snapshot   = true
  deletion_protection     = each.value.deletion_protection
  skip_final_snapshot     = each.value.skip_final_snapshot
  apply_immediately       = each.value.apply_immediately

  performance_insights_enabled    = each.value.performance_insights_enabled
  enabled_cloudwatch_logs_exports = each.value.enabled_cloudwatch_logs_exports

  tags = each.value.tags
}
