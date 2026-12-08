output "access_entries" {
  description = "Per access entry: principal, Kubernetes groups and policy ARNs."
  value = {
    for k, e in aws_eks_access_entry.this : k => {
      principal_arn     = e.principal_arn
      kubernetes_groups = e.kubernetes_groups
      policies          = [for pk, p in local.policy_associations : p.policy_arn if p.entry == k]
    }
  }
}
