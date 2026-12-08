# L4 component: the security groups of a workload account
# (modules/security-groups), one collection unit per account and region.
locals {
  account     = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  region      = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))
}

terraform {
  source = "${get_repo_root()}/modules//security-groups"
}

dependency "vpc" {
  config_path = "${local.account_dir}/${local.region.aws_region}/vpc/vpc"

  # Mocks for init / validate only: a plan always reads the real outputs.
  mock_outputs = {
    vpc_id               = "vpc-00000000000000000"
    private_subnet_cidrs = ["10.0.0.0/19", "10.0.32.0/19", "10.0.64.0/19"]
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  vpc_id      = dependency.vpc.outputs.vpc_id
  name_prefix = local.account.name_prefix

  security_groups = {
    bastion = {
      description = "Bastion: no ingress, reached through SSM Session Manager only"
    }
    postgres = {
      description = "PostgreSQL: from the bastion and from the private subnets (EKS pods)"
      ingress = {
        postgres = {
          description    = "PostgreSQL"
          from_port      = 5432
          to_port        = 5432
          security_group = "bastion"
          cidr_ipv4      = dependency.vpc.outputs.private_subnet_cidrs
        }
      }
    }
  }
}
