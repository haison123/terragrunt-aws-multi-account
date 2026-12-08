output "associations" {
  description = "Per association: id, ARN, namespace, service account and role."
  value = {
    for k, a in aws_eks_pod_identity_association.this : k => {
      id              = a.association_id
      arn             = a.association_arn
      namespace       = a.namespace
      service_account = a.service_account
      role_arn        = a.role_arn
    }
  }
}
