variable "account_name" {
  description = "Account folder name under aws/ (aws-app-dev-01): names the state bucket, like aws/root.hcl."
  type        = string
}

variable "account_id" {
  description = "The account's id, as in its account.hcl (the provider refuses any other account)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must be 12 digits."
  }
}

variable "region" {
  description = "Region of the state bucket: account.hcl state_region, else common.hcl default_region."
  type        = string
  default     = "ap-southeast-1"
}

variable "state_bucket_prefix" {
  description = "common.hcl state_bucket_prefix: the bucket is <prefix>-<account_name>."
  type        = string
  default     = "example-tfstate"
}

variable "mr_lock_prefix" {
  description = "Key prefix of the CI's MR locks in the state bucket (ci/mr_lock.py MR_LOCK_PREFIX)."
  type        = string
  default     = "terragrunt-mr-locks"
}

variable "plan_role_name" {
  description = "common.hcl iac_roles.plan."
  type        = string
  default     = "terragrunt-plan"
}

variable "apply_role_name" {
  description = "common.hcl iac_roles.apply."
  type        = string
  default     = "terragrunt-apply"
}

variable "gitlab_url" {
  description = "GitLab instance URL: OIDC issuer and the `aud` of the jobs' ID tokens ($CI_SERVER_URL)."
  type        = string
  default     = "https://gitlab.com"
}

variable "gitlab_project_path" {
  description = "<group>/<project> of this repository: the only project whose jobs may assume the roles."
  type        = string
}

variable "apply_environment_tier" {
  description = "deployment_tier of the apply job's environment (.gitlab-ci.yml, .aws:apply)."
  type        = string
  default     = "production"
}

variable "human_plan_principal_arns" {
  description = "IAM role ARNs (SSO permission sets, ...) of people who may assume the plan role from their own session. Wildcards allowed."
  type        = list(string)
  default     = []
}

variable "human_apply_principal_arns" {
  description = "IAM role ARNs of people who may assume the apply role (break-glass, local applies). Wildcards allowed."
  type        = list(string)
  default     = []
}

variable "max_session_duration" {
  description = "Maximum session of both roles, in seconds (a long plan refreshes its credentials)."
  type        = number
  default     = 3600
}

variable "noncurrent_state_days" {
  description = "Days a replaced state version is kept (rollback window)."
  type        = number
  default     = 90
}
