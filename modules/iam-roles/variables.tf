variable "name_prefix" {
  description = "Prefix of every role name: <name_prefix>-<key>."
  type        = string
}

variable "defaults" {
  description = "Settings shared by every role. An entry of `roles` overrides any of them."
  type = object({
    path                 = optional(string, "/")
    max_session_duration = optional(number, 3600)
    permissions_boundary = optional(string)
  })
  default = {}
}

variable "roles" {
  description = <<-EOT
    IAM roles, by key. Who may assume a role (at least one):
      trusted_services   AWS service principals (ec2.amazonaws.com, ...)
      pod_identity       EKS Pod Identity (pods.eks.amazonaws.com, with sts:TagSession);
                         the association to a service account is made per
                         cluster (eks-pod-identity, or the add-on in eks-addons)
      trusted_role_arns  IAM roles, possibly in other accounts
    What it may do: managed_policy_arns (name => ARN) and inline_statements.
  EOT
  type = map(object({
    description          = optional(string)
    trusted_services     = optional(list(string), [])
    pod_identity         = optional(bool, false)
    trusted_role_arns    = optional(list(string), [])
    managed_policy_arns  = optional(map(string), {})
    path                 = optional(string)
    max_session_duration = optional(number)
    permissions_boundary = optional(string)
    inline_statements = optional(list(object({
      sid       = optional(string)
      effect    = optional(string, "Allow")
      actions   = list(string)
      resources = list(string)
    })), [])
    tags = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k, r in var.roles : length(r.trusted_services) > 0 || r.pod_identity || length(r.trusted_role_arns) > 0])
    error_message = "Every role needs a trust: trusted_services, pod_identity or trusted_role_arns."
  }

  validation {
    condition = alltrue(flatten([
      for k, r in var.roles : [for s in r.inline_statements : !(contains(s.actions, "*") && contains(s.resources, "*"))]
    ]))
    error_message = "An inline statement may not allow \"*\" on \"*\": attach a managed policy on purpose instead."
  }
}

variable "tags" {
  description = "Tags added to every role (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
