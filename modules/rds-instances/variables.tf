variable "name_prefix" {
  description = "Prefix of every DB identifier: <name_prefix>-<key>."
  type        = string
}

variable "db_subnet_group_name" {
  description = "DB subnet group of the instances (the database subnet group of the vpc/vpc unit)."
  type        = string
}

variable "vpc_security_group_ids" {
  description = "Security groups of every instance (an instance may set its own)."
  type        = list(string)
  default     = []
}

variable "defaults" {
  description = "Settings shared by every instance. An entry of `instances` overrides any of them."
  type = object({
    engine                          = optional(string, "postgres")
    engine_version                  = optional(string, "17")
    family                          = optional(string, "postgres17")
    major_engine_version            = optional(string, "17")
    instance_class                  = optional(string, "db.t4g.micro")
    allocated_storage               = optional(number, 20)
    max_allocated_storage           = optional(number, 100)
    storage_type                    = optional(string, "gp3")
    multi_az                        = optional(bool, false)
    port                            = optional(number, 5432)
    username                        = optional(string, "dbadmin")
    backup_retention_period         = optional(number, 7)
    backup_window                   = optional(string, "03:00-04:00")
    maintenance_window              = optional(string, "sun:04:30-sun:05:30")
    deletion_protection             = optional(bool, true)
    skip_final_snapshot             = optional(bool, false)
    apply_immediately               = optional(bool, false)
    performance_insights_enabled    = optional(bool, false)
    enabled_cloudwatch_logs_exports = optional(list(string), [])
    parameters = optional(list(object({
      name         = string
      value        = string
      apply_method = optional(string)
    })), [])
  })
  default = {}
}

variable "instances" {
  description = "DB instances to create, by key. Unset attributes fall back to `defaults`; `tags` are merged."
  type = map(object({
    db_name                         = optional(string)
    engine                          = optional(string)
    engine_version                  = optional(string)
    family                          = optional(string)
    major_engine_version            = optional(string)
    instance_class                  = optional(string)
    allocated_storage               = optional(number)
    max_allocated_storage           = optional(number)
    storage_type                    = optional(string)
    multi_az                        = optional(bool)
    port                            = optional(number)
    username                        = optional(string)
    vpc_security_group_ids          = optional(list(string))
    backup_retention_period         = optional(number)
    backup_window                   = optional(string)
    maintenance_window              = optional(string)
    deletion_protection             = optional(bool)
    skip_final_snapshot             = optional(bool)
    apply_immediately               = optional(bool)
    performance_insights_enabled    = optional(bool)
    enabled_cloudwatch_logs_exports = optional(list(string))
    parameters = optional(list(object({
      name         = string
      value        = string
      apply_method = optional(string)
    })))
    tags = optional(map(string), {})
  }))
  default = {}
}

variable "tags" {
  description = "Tags added to every resource of this module (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
