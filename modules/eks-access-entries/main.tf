# EKS access entries of one cluster - who may use the Kubernetes API and with
# which rights - a unit of their own: eks/<cluster>/access-entries.
# Cluster admins are not here: they are created with the cluster
# (eks-cluster admin_principal_arns), so the cluster is never without one.
#
# Rights come from either or both of:
#   - EKS access policies (AmazonEKSViewPolicy, AmazonEKSEditPolicy, ...),
#     for the whole cluster or for some namespaces only
#   - Kubernetes groups, bound by RBAC inside the cluster (RoleBinding /
#     ClusterRoleBinding, deployed with the workloads)
# terraform-aws-modules creates access entries only inside its eks module,
# hence plain resources.

data "aws_partition" "current" {}

locals {
  policy_associations = merge([
    for entry, e in var.access_entries : {
      for name, p in e.policies : "${entry}/${name}" => {
        entry      = entry
        policy_arn = startswith(p.policy, "arn:") ? p.policy : "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/${p.policy}"
        namespaces = p.namespaces
      }
    }
  ]...)
}

resource "aws_eks_access_entry" "this" {
  for_each = var.access_entries

  cluster_name      = var.cluster_name
  principal_arn     = each.value.principal_arn
  type              = "STANDARD"
  kubernetes_groups = each.value.kubernetes_groups

  tags = var.tags
}

resource "aws_eks_access_policy_association" "this" {
  for_each = local.policy_associations

  cluster_name  = var.cluster_name
  principal_arn = aws_eks_access_entry.this[each.value.entry].principal_arn
  policy_arn    = each.value.policy_arn

  access_scope {
    type       = length(each.value.namespaces) > 0 ? "namespace" : "cluster"
    namespaces = length(each.value.namespaces) > 0 ? each.value.namespaces : null
  }
}
