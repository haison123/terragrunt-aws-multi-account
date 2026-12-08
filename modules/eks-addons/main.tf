# The EKS add-ons that run on nodes (coredns, aws-ebs-csi-driver,
# metrics-server, ...), a unit of their own: eks/<cluster>/addons, applied
# after the node groups. terraform-aws-modules has no add-on module of its
# own (its eks module installs them with the control plane), hence plain
# resources.
#
#   - add-on IAM through Pod Identity: the add-on owns its association
#     (pod_identity_role_arn + service_account), no IRSA
#   - conflicts with fields changed outside Terraform are overwritten on
#     update; on create an existing self-managed install is left alone
#     (NONE) so the apply fails instead of silently replacing it
#   - preserve: deleting the add-on from Terraform leaves its workloads
#     running in the cluster

resource "aws_eks_addon" "this" {
  for_each = var.addons

  cluster_name         = var.cluster_name
  addon_name           = each.key
  addon_version        = each.value.addon_version
  configuration_values = each.value.configuration_values

  resolve_conflicts_on_create = "NONE"
  resolve_conflicts_on_update = "OVERWRITE"
  preserve                    = true

  dynamic "pod_identity_association" {
    for_each = each.value.pod_identity_role_arn == null ? [] : [each.value]

    content {
      role_arn        = pod_identity_association.value.pod_identity_role_arn
      service_account = pod_identity_association.value.service_account
    }
  }

  timeouts {
    create = "30m"
    update = "30m"
  }

  tags = var.tags
}
