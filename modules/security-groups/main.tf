# A collection of security groups (terraform-aws-modules/security-group v6),
# one map entry each, with the rules of this organisation built in:
#   - ingress from the internet is refused unless the security group opts in
#     (allow_public_ingress), on top of the Checkov hard-fail in CI
#   - egress defaults to "all traffic" explicitly (v6 adds no default rule)
#   - a rule may reference another security group of the same unit by key
#
# Rules between security groups of this map cannot be passed to the module:
# module.sg["a"] referencing module.sg["b"] is a dependency cycle for
# Terraform. They are created here as standalone rules after every group
# exists, and a group that has such rules turns off the module's exclusive
# rule management (it would revert them as out-of-band rules).

locals {
  default_egress = {
    all = {
      description       = "All traffic"
      ip_protocol       = "-1"
      from_port         = null
      to_port           = null
      cidr_ipv4         = ["0.0.0.0/0"]
      cidr_ipv6         = []
      prefix_list_id    = null
      security_group_id = null
      security_group    = null
      self              = false
    }
  }

  groups = {
    for k, sg in var.security_groups : k => merge(sg, { egress = sg.egress != null ? sg.egress : local.default_egress })
  }

  # One module rule per source, keyed "<rule key>/<source>". Sources that are
  # another group of this map (security_group) are left out (see above).
  module_rules = {
    for k, sg in local.groups : k => {
      for dir in ["ingress", "egress"] : dir => merge({}, [
        for rk, r in sg[dir] : {
          for s in concat(
            [for c in r.cidr_ipv4 : { id = c, cidr_ipv4 = c, cidr_ipv6 = null, prefix_list_id = null, referenced_security_group_id = null }],
            [for c in r.cidr_ipv6 : { id = c, cidr_ipv4 = null, cidr_ipv6 = c, prefix_list_id = null, referenced_security_group_id = null }],
            r.prefix_list_id == null ? [] : [{ id = r.prefix_list_id, cidr_ipv4 = null, cidr_ipv6 = null, prefix_list_id = r.prefix_list_id, referenced_security_group_id = null }],
            r.security_group_id == null ? [] : [{ id = r.security_group_id, cidr_ipv4 = null, cidr_ipv6 = null, prefix_list_id = null, referenced_security_group_id = r.security_group_id }],
            r.self ? [{ id = "self", cidr_ipv4 = null, cidr_ipv6 = null, prefix_list_id = null, referenced_security_group_id = "self" }] : [],
            ) : "${rk}/${s.id}" => {
            description                  = r.description
            ip_protocol                  = r.ip_protocol
            from_port                    = r.ip_protocol == "-1" ? null : r.from_port
            to_port                      = r.ip_protocol == "-1" ? null : r.to_port
            cidr_ipv4                    = s.cidr_ipv4
            cidr_ipv6                    = s.cidr_ipv6
            prefix_list_id               = s.prefix_list_id
            referenced_security_group_id = s.referenced_security_group_id
          }
        }
      ]...)
    }
  }

  # Rules whose source / destination is another group of this map.
  key_rules = merge({}, [
    for k, sg in local.groups : merge({}, [
      for dir in ["ingress", "egress"] : {
        for rk, r in sg[dir] : "${k}/${dir}/${rk}" => {
          group = k
          dir   = dir
          peer  = r.security_group
          rule  = r
        } if r.security_group != null
      }
    ]...)
  ]...)

  groups_with_key_rules = distinct([for r in values(local.key_rules) : r.group])
}

module "sg" {
  source  = "terraform-aws-modules/security-group/aws"
  version = "6.0.0"

  for_each = local.groups

  name            = "${var.name_prefix}-${each.key}"
  use_name_prefix = false
  description     = each.value.description
  vpc_id          = var.vpc_id

  ingress_rules = local.module_rules[each.key].ingress
  egress_rules  = local.module_rules[each.key].egress

  enable_exclusive_rules = !contains(local.groups_with_key_rules, each.key)

  tags = merge(var.tags, { Name = "${var.name_prefix}-${each.key}" }, each.value.tags)
}

resource "aws_vpc_security_group_ingress_rule" "peer" {
  for_each = { for k, r in local.key_rules : k => r if r.dir == "ingress" }

  security_group_id            = module.sg[each.value.group].id
  referenced_security_group_id = module.sg[each.value.peer].id
  description                  = each.value.rule.description
  ip_protocol                  = each.value.rule.ip_protocol
  from_port                    = each.value.rule.ip_protocol == "-1" ? null : each.value.rule.from_port
  to_port                      = each.value.rule.ip_protocol == "-1" ? null : each.value.rule.to_port

  tags = var.tags
}

resource "aws_vpc_security_group_egress_rule" "peer" {
  for_each = { for k, r in local.key_rules : k => r if r.dir == "egress" }

  security_group_id            = module.sg[each.value.group].id
  referenced_security_group_id = module.sg[each.value.peer].id
  description                  = each.value.rule.description
  ip_protocol                  = each.value.rule.ip_protocol
  from_port                    = each.value.rule.ip_protocol == "-1" ? null : each.value.rule.from_port
  to_port                      = each.value.rule.ip_protocol == "-1" ? null : each.value.rule.to_port

  tags = var.tags
}
