# A collection of EC2 instances (terraform-aws-modules/ec2-instance), one map
# entry each, with the guardrails of this organisation built in:
#   - no SSH: no key pair, no public IP; access through SSM Session Manager
#     (AmazonSSMManagedInstanceCore on every instance role)
#   - IMDSv2 only (http_tokens = required, hop limit 1)
#   - encrypted gp3 root volume
#   - security groups come from the vpc/security-groups unit, never created here
#   - the AMI follows an SSM parameter, changes ignored by default (no
#     replacement on every new AMI; replace on purpose with ignore_ami_changes = false)

data "aws_partition" "current" {}

locals {
  ssm_core_policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"

  instances = {
    for k, v in var.instances : k => {
      instance_type           = coalesce(v.instance_type, var.defaults.instance_type)
      ami                     = v.ami
      ami_ssm_parameter       = coalesce(v.ami_ssm_parameter, var.defaults.ami_ssm_parameter)
      ignore_ami_changes      = coalesce(v.ignore_ami_changes, var.defaults.ignore_ami_changes)
      subnet_id               = v.subnet_id != null ? v.subnet_id : element(var.subnet_ids, v.subnet_index)
      vpc_security_group_ids  = v.vpc_security_group_ids != null ? v.vpc_security_group_ids : var.vpc_security_group_ids
      root_volume_size        = coalesce(v.root_volume_size, var.defaults.root_volume_size)
      iam_role_policies       = merge({ AmazonSSMManagedInstanceCore = local.ssm_core_policy_arn }, var.defaults.iam_role_policies, v.iam_role_policies)
      user_data               = v.user_data != null ? v.user_data : var.defaults.user_data
      monitoring              = coalesce(v.monitoring, var.defaults.monitoring)
      disable_api_termination = coalesce(v.disable_api_termination, var.defaults.disable_api_termination)
      tags                    = merge(var.tags, v.tags)
    }
  }
}

module "instance" {
  source  = "terraform-aws-modules/ec2-instance/aws"
  version = "6.4.1"

  for_each = local.instances

  name          = "${var.name_prefix}-${each.key}"
  instance_type = each.value.instance_type

  ami                = each.value.ami
  ami_ssm_parameter  = each.value.ami_ssm_parameter
  ignore_ami_changes = each.value.ignore_ami_changes

  subnet_id                   = each.value.subnet_id
  vpc_security_group_ids      = each.value.vpc_security_group_ids
  associate_public_ip_address = false
  create_security_group       = false

  metadata_options = {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device = {
    encrypted             = true
    type                  = "gp3"
    size                  = each.value.root_volume_size
    delete_on_termination = true
  }

  create_iam_instance_profile = true
  iam_role_name               = "${var.name_prefix}-${each.key}"
  iam_role_use_name_prefix    = false
  iam_role_description        = "Instance role of ${var.name_prefix}-${each.key}"
  iam_role_policies           = each.value.iam_role_policies

  user_data               = each.value.user_data
  monitoring              = each.value.monitoring
  disable_api_termination = each.value.disable_api_termination

  tags = each.value.tags
}
