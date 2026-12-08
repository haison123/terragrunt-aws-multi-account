# EKS cluster app-prd. Every unit of this folder belongs to it - the control
# plane (cluster/), one unit per node group (node-group-<name>/), the add-ons
# that need nodes (addons/), Pod Identity associations (pod-identity/) and
# access entries (access-entries/) - and reads its name and version here.
# root.hcl exposes cluster_name as include.root.locals.eks_cluster.
locals {
  cluster_name = "app-prd"

  # Control plane version, promoted one environment at a time. Upgrade:
  # add the version's line to aws/_envcommon/eks/versions.hcl, change it
  # here, then replace the node groups (docs/structure.md, EKS upgrades).
  kubernetes_version = "1.37"
}
