# The control plane of one EKS cluster (terraform-aws-modules/eks v21), with
# the conventions of this organisation built in:
#   - private API endpoint; public only on request and never to 0.0.0.0/0
#   - access entries only (authentication_mode API, no aws-auth ConfigMap);
#     the creator - the apply role of the account - and admin_principal_arns
#     are cluster-admin. Every other principal: the eks/<cluster>/access-entries unit
#   - workload IAM through EKS Pod Identity: the agent add-on is always
#     installed, no IRSA / OIDC provider. Associations: eks/<cluster>/pod-identity
#   - secrets encrypted with a KMS key of the cluster, control plane logs on
#   - the cluster security group and the node security group (with the
#     module's recommended node <-> control plane rules) are created here;
#     node groups are separate units (eks/<cluster>/node-group-<name>) and
#     attach the node security group.
#
# Only the add-ons a node needs to become Ready are installed here, before any
# node exists (before_compute). coredns, CSI drivers and the like need running
# nodes: created with the control plane they would wait DEGRADED until the
# node groups - a later unit - exist, and the apply would time out. They live
# in the eks/<cluster>/addons unit, which runs after the node groups.

data "aws_partition" "current" {}

locals {
  partition = data.aws_partition.current.partition

  addons = {
    for name, a in var.addons : name => {
      addon_version        = a.addon_version
      most_recent          = a.addon_version == null
      configuration_values = a.configuration_values
      before_compute       = true
    }
  }

  access_entries = {
    for i, arn in var.admin_principal_arns : "admin-${i}" => {
      principal_arn = arn
      policy_associations = {
        admin = {
          policy_arn   = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = var.vpc_id
  subnet_ids               = var.subnet_ids
  control_plane_subnet_ids = length(var.control_plane_subnet_ids) > 0 ? var.control_plane_subnet_ids : var.subnet_ids

  endpoint_private_access      = true
  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access ? var.endpoint_public_access_cidrs : []

  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true
  access_entries                           = local.access_entries

  enable_irsa = false

  enabled_log_types                      = var.enabled_log_types
  cloudwatch_log_group_retention_in_days = var.log_retention_days
  deletion_protection                    = var.deletion_protection

  security_group_additional_rules = {
    for k, r in var.api_ingress_cidrs : k => {
      description = r.description
      type        = "ingress"
      protocol    = "tcp"
      from_port   = 443
      to_port     = 443
      cidr_blocks = r.cidr_blocks
    }
  }

  addons = local.addons

  tags = var.tags
}
