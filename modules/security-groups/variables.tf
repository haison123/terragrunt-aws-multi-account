variable "vpc_id" {
  description = "VPC of every security group."
  type        = string
}

variable "name_prefix" {
  description = "Prefix of every security group name: <name_prefix>-<key>."
  type        = string
}

variable "security_groups" {
  description = <<-EOT
    Security groups, by key. Each rule of `ingress` / `egress` names its
    ports and any number of sources:
      cidr_ipv4 / cidr_ipv6  lists of CIDRs (one AWS rule per CIDR)
      prefix_list_id         a managed prefix list
      security_group_id      a security group outside this unit
      security_group         another security group of this map, by key
      self                   the security group itself
    `egress` left unset = all traffic to anywhere. Ingress from 0.0.0.0/0 or
    ::/0 needs allow_public_ingress = true on that security group.
  EOT
  type = map(object({
    description          = string
    allow_public_ingress = optional(bool, false)
    ingress = optional(map(object({
      description       = optional(string)
      ip_protocol       = optional(string, "tcp")
      from_port         = optional(number)
      to_port           = optional(number)
      cidr_ipv4         = optional(list(string), [])
      cidr_ipv6         = optional(list(string), [])
      prefix_list_id    = optional(string)
      security_group_id = optional(string)
      security_group    = optional(string)
      self              = optional(bool, false)
    })), {})
    egress = optional(map(object({
      description       = optional(string)
      ip_protocol       = optional(string, "tcp")
      from_port         = optional(number)
      to_port           = optional(number)
      cidr_ipv4         = optional(list(string), [])
      cidr_ipv6         = optional(list(string), [])
      prefix_list_id    = optional(string)
      security_group_id = optional(string)
      security_group    = optional(string)
      self              = optional(bool, false)
    })))
    tags = optional(map(string), {})
  }))

  validation {
    condition = alltrue(flatten([
      for k, sg in var.security_groups : [
        for rk, r in sg.ingress : sg.allow_public_ingress || (!contains(r.cidr_ipv4, "0.0.0.0/0") && !contains(r.cidr_ipv6, "::/0"))
      ]
    ]))
    error_message = "Ingress from 0.0.0.0/0 or ::/0 needs allow_public_ingress = true on that security group (and a reason in a comment)."
  }

  validation {
    condition = alltrue(flatten([
      for k, sg in var.security_groups : [
        for rk, r in merge(sg.ingress, coalesce(sg.egress, {})) :
        length(r.cidr_ipv4) + length(r.cidr_ipv6) + length(compact([r.prefix_list_id, r.security_group_id, r.security_group])) + (r.self ? 1 : 0) > 0
      ]
    ]))
    error_message = "Every rule needs at least one source or destination (cidr_ipv4, cidr_ipv6, prefix_list_id, security_group_id, security_group or self)."
  }

  validation {
    condition = alltrue(flatten([
      for k, sg in var.security_groups : [
        for rk, r in merge(sg.ingress, coalesce(sg.egress, {})) : r.security_group == null || contains(keys(var.security_groups), coalesce(r.security_group, "-"))
      ]
    ]))
    error_message = "A rule's security_group must be the key of another security group of this map."
  }
}

variable "tags" {
  description = "Tags added to every resource of this module (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
