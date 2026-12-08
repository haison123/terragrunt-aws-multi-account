# EKS Pod Identity associations of one cluster, a unit of their own:
# eks/<cluster>/pod-identity. An association binds a Kubernetes service
# account (namespace/name) to an IAM role; pods using that service account
# get the role's credentials from the Pod Identity agent.
#
# The roles live in the account's _global/iam/roles unit (trust
# pods.eks.amazonaws.com, iam-roles module `pod_identity = true`), so a role
# survives a cluster rebuild and one role can serve the same workload on
# several clusters. Add-ons are not here: an add-on owns its association
# (eks/<cluster>/addons).

resource "aws_eks_pod_identity_association" "this" {
  for_each = var.associations

  cluster_name    = var.cluster_name
  namespace       = each.value.namespace
  service_account = each.value.service_account
  role_arn        = each.value.role_arn

  tags = merge(var.tags, each.value.tags)
}
