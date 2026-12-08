# L4 component: the control plane of an EKS cluster (modules/eks-cluster).
# Unit: <account>/<region>/eks/<cluster>/cluster. The cluster name and its
# Kubernetes version come from <cluster>/cluster.hcl; the add-on builds from
# versions.hcl.
#
# The other units of a cluster folder, applied in this order:
#   cluster  ->  node-group-<name> (one unit per group)  ->  addons
#   cluster  ->  pod-identity, access-entries
locals {
  account     = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  region      = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals
  cluster     = read_terragrunt_config(find_in_parent_folders("cluster.hcl")).locals
  versions    = read_terragrunt_config("${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/versions.hcl").locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))

  addon_versions = local.versions.addons[local.cluster.kubernetes_version]
}

terraform {
  source = "${get_repo_root()}/modules//eks-cluster"
}

dependency "vpc" {
  config_path = "${local.account_dir}/${local.region.aws_region}/vpc/vpc"

  mock_outputs = {
    vpc_id             = "vpc-00000000000000000"
    private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002", "subnet-00000000000000003"]
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  name               = local.cluster.cluster_name
  kubernetes_version = local.cluster.kubernetes_version

  vpc_id     = dependency.vpc.outputs.vpc_id
  subnet_ids = dependency.vpc.outputs.private_subnet_ids

  # Node DaemonSets only; the add-ons that need nodes: the addons unit.
  addons = {
    for name in ["vpc-cni", "kube-proxy", "eks-pod-identity-agent"] : name => {
      addon_version = local.addon_versions[name]
    }
  }

  # Break-glass admins, created with the cluster. Every other principal: the
  # access-entries unit.
  admin_principal_arns = ["arn:aws:iam::${local.account.account_id}:role/${local.account.cluster_admin_role_name}"]
}
