variable "name_prefix" {
  description = "Prefix of every name: instance and IAM role <name_prefix>-<key>."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets the instances are spread over (an instance picks one with subnet_index, or sets its own subnet_id)."
  type        = list(string)
  default     = []
}

variable "vpc_security_group_ids" {
  description = "Security groups of every instance (an instance may set its own)."
  type        = list(string)
  default     = []
}

variable "defaults" {
  description = "Settings shared by every instance. An entry of `instances` overrides any of them."
  type = object({
    instance_type           = optional(string, "t3.micro")
    ami_ssm_parameter       = optional(string, "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64")
    ignore_ami_changes      = optional(bool, true)
    root_volume_size        = optional(number, 20)
    iam_role_policies       = optional(map(string), {})
    user_data               = optional(string)
    monitoring              = optional(bool, false)
    disable_api_termination = optional(bool, false)
  })
  default = {}
}

variable "instances" {
  description = <<-EOT
    Instances to create, by key. Unset attributes fall back to `defaults`;
    `iam_role_policies` and `tags` are merged with them. The subnet is
    `subnet_id`, else `subnet_ids[subnet_index]` (spread instances across
    AZs with subnet_index).
  EOT
  type = map(object({
    instance_type           = optional(string)
    ami                     = optional(string)
    ami_ssm_parameter       = optional(string)
    ignore_ami_changes      = optional(bool)
    subnet_id               = optional(string)
    subnet_index            = optional(number, 0)
    vpc_security_group_ids  = optional(list(string))
    root_volume_size        = optional(number)
    iam_role_policies       = optional(map(string), {})
    user_data               = optional(string)
    monitoring              = optional(bool)
    disable_api_termination = optional(bool)
    tags                    = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in var.instances : v.subnet_id != null || length(var.subnet_ids) > 0])
    error_message = "Every instance needs a subnet: set its subnet_id or subnet_ids."
  }
}

variable "tags" {
  description = "Tags added to every resource of this module (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
