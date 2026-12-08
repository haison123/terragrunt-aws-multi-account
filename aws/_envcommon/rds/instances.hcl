# L4 component: the RDS instances of a workload account (modules/rds-instances).
# The sizing lives in locals.defaults so a unit can change one value without
# restating the rest:
#   defaults = merge(include.envcommon.locals.defaults, { instance_class = "db.m7g.large" })
locals {
  account     = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  region      = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))

  defaults = {
    engine               = "postgres"
    engine_version       = "17"
    family               = "postgres17"
    major_engine_version = "17"

    instance_class        = "db.t4g.micro"
    allocated_storage     = 20
    max_allocated_storage = 100
    multi_az              = false

    backup_retention_period = 7
    deletion_protection     = true
    skip_final_snapshot     = false

    enabled_cloudwatch_logs_exports = ["postgresql"]
  }
}

terraform {
  source = "${get_repo_root()}/modules//rds-instances"
}

dependency "vpc" {
  config_path = "${local.account_dir}/${local.region.aws_region}/vpc/vpc"

  mock_outputs = {
    database_subnet_group_name = "mock-db-subnet-group"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

dependency "security_groups" {
  config_path = "${local.account_dir}/${local.region.aws_region}/vpc/security-groups"

  mock_outputs = {
    security_group_ids = { bastion = "sg-00000000000000001", postgres = "sg-00000000000000002" }
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  name_prefix            = local.account.name_prefix
  db_subnet_group_name   = dependency.vpc.outputs.database_subnet_group_name
  vpc_security_group_ids = [dependency.security_groups.outputs.security_group_ids["postgres"]]

  defaults = local.defaults

  instances = {
    postgres = {
      db_name = local.account.workload
    }
  }
}
