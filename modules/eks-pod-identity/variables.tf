variable "cluster_name" {
  description = "Name of the EKS cluster."
  type        = string
}

variable "associations" {
  description = "Pod Identity associations by name (usually the workload): the service account (namespace/name) and the IAM role it gets."
  type = map(object({
    namespace       = string
    service_account = string
    role_arn        = string
    tags            = optional(map(string), {})
  }))
  default = {}

  validation {
    condition = length(distinct([for k, a in var.associations : "${a.namespace}/${a.service_account}"])) == length(var.associations)
    # EKS allows one association per service account.
    error_message = "Two associations name the same namespace/service_account."
  }

  validation {
    condition     = alltrue([for k, a in var.associations : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/", a.role_arn))])
    error_message = "role_arn must be an IAM role ARN."
  }
}

variable "tags" {
  description = "Tags added to every association (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
