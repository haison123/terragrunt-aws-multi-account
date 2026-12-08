# One EKS managed node group (terraform-aws-modules/eks v21,
# modules/eks-managed-node-group), a unit of its own: eks/<cluster>/node-group-<name>.
# Conventions built in:
#   - the name ends with the Kubernetes version the group runs (general-1-37)
#     and the version is read from it: a group never changes version in place.
#     An upgrade adds general-1-38, drains general-1-37, then deletes its
#     folder (docs/structure.md, EKS upgrades)
#   - the AMI release is fixed when the group is created (no "latest" lookup
#     at every plan, which would roll the nodes on any apply); set
#     ami_release_version to move it on purpose
#   - its own launch template: the cluster's node security group, encrypted
#     gp3 root volume, IMDSv2 with hop limit 1 (pods cannot reach the node
#     role), tags on instances, volumes and ENIs
#   - its own node role, with SSM (Session Manager instead of SSH keys)
#   - desired_size is left to the cluster autoscaler after creation (the
#     upstream module ignores it)

data "aws_partition" "current" {}

locals {
  kubernetes_version = join(".", regex("-([0-9]+)-([0-9]+)$", var.name))
}

module "node_group" {
  source  = "terraform-aws-modules/eks/aws//modules/eks-managed-node-group"
  version = "21.30.2"

  name            = var.name
  use_name_prefix = false

  cluster_name       = var.cluster_name
  kubernetes_version = local.kubernetes_version

  # Node bootstrap (nodeadm on AL2023)
  cluster_endpoint     = var.cluster_endpoint
  cluster_auth_base64  = var.cluster_certificate_authority_data
  cluster_service_cidr = var.cluster_service_cidr

  subnet_ids             = var.subnet_ids
  vpc_security_group_ids = [var.node_security_group_id]

  ami_type                       = var.ami_type
  ami_release_version            = var.ami_release_version
  use_latest_ami_release_version = false

  instance_types = var.instance_types
  capacity_type  = var.capacity_type
  min_size       = var.min_size
  max_size       = var.max_size
  desired_size   = var.desired_size

  labels = merge(var.labels, { "node-group" = var.name })
  taints = var.taints

  update_config = {
    max_unavailable_percentage = var.max_unavailable_percentage
  }

  launch_template_name            = "${var.cluster_name}-${var.name}"
  launch_template_use_name_prefix = false
  launch_template_description     = "EKS node group ${var.name} of ${var.cluster_name}"

  block_device_mappings = {
    root = {
      device_name = "/dev/xvda"
      ebs = {
        volume_size           = var.disk_size
        volume_type           = "gp3"
        encrypted             = true
        delete_on_termination = true
      }
    }
  }

  metadata_options = {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  iam_role_name            = "${var.cluster_name}-${var.name}-node"
  iam_role_use_name_prefix = false
  iam_role_description     = "Nodes of EKS node group ${var.name} (${var.cluster_name})"
  iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  tags = merge(var.tags, { NodeGroup = var.name })
}
