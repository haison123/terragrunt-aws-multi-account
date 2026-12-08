# L4 component: the EC2 instances of a workload account (modules/ec2-instances).
# Today a single SSM-only bastion in a private subnet.
locals {
  account     = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  region      = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))
}

terraform {
  source = "${get_repo_root()}/modules//ec2-instances"
}

dependency "vpc" {
  config_path = "${local.account_dir}/${local.region.aws_region}/vpc/vpc"

  mock_outputs = {
    private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002", "subnet-00000000000000003"]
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
  name_prefix = local.account.name_prefix
  subnet_ids  = dependency.vpc.outputs.private_subnet_ids

  defaults = {
    instance_type = "t3.micro"
  }

  instances = {
    bastion = {
      vpc_security_group_ids = [dependency.security_groups.outputs.security_group_ids["bastion"]]
    }
  }
}
