# A collection of IAM roles (terraform-aws-modules/iam//modules/iam-role), one
# map entry each. The wrapper turns three intents - AWS service, EKS Pod
# Identity, other roles - into the trust policy, so a unit never writes a
# trust document by hand, and refuses an inline "*" on "*".

locals {
  d = var.defaults

  roles = {
    for k, r in var.roles : k => {
      description          = coalesce(r.description, "${var.name_prefix}-${k}")
      path                 = coalesce(r.path, local.d.path)
      max_session_duration = coalesce(r.max_session_duration, local.d.max_session_duration)
      permissions_boundary = r.permissions_boundary != null ? r.permissions_boundary : local.d.permissions_boundary
      managed_policy_arns  = r.managed_policy_arns
      tags                 = merge(var.tags, r.tags)

      # Every candidate statement, then only those the role asks for (one
      # shape for all, so the map has a single element type).
      trust = {
        for sid, s in {
          services = {
            enabled    = length(r.trusted_services) > 0
            actions    = ["sts:AssumeRole"]
            principals = [{ type = "Service", identifiers = r.trusted_services }]
          }
          eks_pod_identity = {
            enabled    = r.pod_identity
            actions    = ["sts:AssumeRole", "sts:TagSession"]
            principals = [{ type = "Service", identifiers = ["pods.eks.amazonaws.com"] }]
          }
          roles = {
            enabled    = length(r.trusted_role_arns) > 0
            actions    = ["sts:AssumeRole"]
            principals = [{ type = "AWS", identifiers = r.trusted_role_arns }]
          }
        } : sid => { actions = s.actions, principals = s.principals } if s.enabled
      }

      inline = {
        for i, s in r.inline_statements : coalesce(s.sid, "statement${i}") => {
          sid       = s.sid
          effect    = s.effect
          actions   = s.actions
          resources = s.resources
        }
      }
    }
  }
}

module "role" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role"
  version = "6.12.0"

  for_each = local.roles

  name                 = "${var.name_prefix}-${each.key}"
  use_name_prefix      = false
  description          = each.value.description
  path                 = each.value.path
  max_session_duration = each.value.max_session_duration
  permissions_boundary = each.value.permissions_boundary

  trust_policy_permissions = each.value.trust
  policies                 = each.value.managed_policy_arns

  create_inline_policy      = length(each.value.inline) > 0
  inline_policy_permissions = length(each.value.inline) > 0 ? each.value.inline : null

  tags = each.value.tags
}
