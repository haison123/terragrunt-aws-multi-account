variable "cluster_name" {
  description = "Name of the EKS cluster."
  type        = string
}

variable "access_entries" {
  description = <<-EOT
    Access entries by name. Each is one IAM principal and its rights:
      policies           EKS access policies by name: policy = a policy name
                         (AmazonEKSViewPolicy) or ARN; namespaces = [] for the
                         whole cluster, else only those namespaces
      kubernetes_groups  groups the principal belongs to in Kubernetes, bound
                         by RBAC in the cluster
    Cluster-admin is refused here: the eks-cluster module grants it
    (admin_principal_arns).
  EOT
  type = map(object({
    principal_arn     = string
    kubernetes_groups = optional(list(string), [])
    policies = optional(map(object({
      policy     = string
      namespaces = optional(list(string), [])
    })), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k, e in var.access_entries : length(e.policies) > 0 || length(e.kubernetes_groups) > 0])
    error_message = "An access entry without policies or kubernetes_groups grants nothing."
  }

  validation {
    condition = alltrue(flatten([
      for k, e in var.access_entries : [for n, p in e.policies : !endswith(p.policy, "AmazonEKSClusterAdminPolicy")]
    ]))
    error_message = "Cluster-admin is granted with the cluster (eks-cluster admin_principal_arns), not here."
  }

  validation {
    condition     = alltrue([for k, e in var.access_entries : !contains(e.kubernetes_groups, "system:masters")])
    error_message = "system:masters cannot be given through an access entry."
  }

  validation {
    condition     = length(distinct([for k, e in var.access_entries : e.principal_arn])) == length(var.access_entries)
    error_message = "A principal has one access entry per cluster."
  }
}

variable "tags" {
  description = "Tags added to every access entry (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
