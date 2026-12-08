variable "name_prefix" {
  description = "Prefix of every bucket name: <name_prefix>-<key>. Bucket names are global: include the organisation and the account (e.g. example-app-dev)."
  type        = string
}

variable "defaults" {
  description = "Settings shared by every bucket. An entry of `buckets` overrides any of them."
  type = object({
    versioning             = optional(bool, true)
    kms_key_arn            = optional(string)
    force_destroy          = optional(bool, false)
    noncurrent_days        = optional(number, 90)
    expiration_days        = optional(number)
    abort_multipart_days   = optional(number, 7)
    intelligent_tiering_at = optional(number)
  })
  default = {}
}

variable "buckets" {
  description = "Buckets to create, by key. Unset attributes fall back to `defaults`; `tags` are merged."
  type = map(object({
    versioning             = optional(bool)
    kms_key_arn            = optional(string)
    force_destroy          = optional(bool)
    noncurrent_days        = optional(number)
    expiration_days        = optional(number)
    abort_multipart_days   = optional(number)
    intelligent_tiering_at = optional(number)
    tags                   = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.buckets) : can(regex("^[a-z0-9][a-z0-9-]*[a-z0-9]$", k))])
    error_message = "Bucket keys are part of the bucket name: lowercase letters, digits and hyphens."
  }
}

variable "tags" {
  description = "Tags added to every bucket of this module (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
