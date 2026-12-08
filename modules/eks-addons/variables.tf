variable "cluster_name" {
  description = "Name of the EKS cluster."
  type        = string
}

variable "addons" {
  description = <<-EOT
    EKS add-ons by name. addon_version is required: a pinned build, promoted
    with the Kubernetes version (aws/_envcommon/eks/versions.hcl).
    pod_identity_role_arn + service_account give the add-on its IAM role
    through Pod Identity.
  EOT
  type = map(object({
    addon_version         = string
    configuration_values  = optional(string)
    pod_identity_role_arn = optional(string)
    service_account       = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k, a in var.addons : (a.pod_identity_role_arn == null) == (a.service_account == null)])
    error_message = "pod_identity_role_arn and service_account go together."
  }

  validation {
    condition     = alltrue([for k in keys(var.addons) : !contains(["vpc-cni", "kube-proxy", "eks-pod-identity-agent"], k)])
    error_message = "vpc-cni, kube-proxy and eks-pod-identity-agent are installed with the control plane (eks-cluster, before any node)."
  }
}

variable "tags" {
  description = "Tags added to every add-on (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
