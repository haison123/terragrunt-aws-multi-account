variable "policies" {
  description = <<-EOT
    Service control policies, by name: the policy document (JSON) and the
    organisation root, OU or account ids it attaches to. Runs in the management
    account only.
  EOT
  type = map(object({
    description = string
    content     = string
    target_ids  = list(string)
  }))

  validation {
    condition     = alltrue([for k, v in var.policies : can(jsondecode(v.content))])
    error_message = "Every policy content must be a valid JSON document."
  }

  validation {
    # AWS limit: 5,120 characters per SCP, counted without whitespace.
    condition     = alltrue([for k, v in var.policies : try(length(jsonencode(jsondecode(v.content))) <= 5120, true)])
    error_message = "An SCP is limited to 5,120 characters (minified): split it."
  }

  validation {
    condition     = alltrue([for k, v in var.policies : length(v.target_ids) > 0])
    error_message = "Every policy needs at least one target (root, OU or account id)."
  }
}

variable "tags" {
  description = "Tags added to every policy (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
