# L4 component: one EKS managed node group (modules/eks-node-group).
# Unit: <account>/<region>/eks/<cluster>/node-group-<name>. The node group
# name comes from the folder - and with it the Kubernetes version of its
# nodes (general-1-37 runs 1.37) - so adding a group is copying a folder, and
# an upgrade is a new folder plus deleting the old one (docs/structure.md).
#
# The inputs below are the defaults of every group; a unit sets only what
# differs (instance types, capacity type, sizes, labels, taints).
locals {
  region      = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))
  cluster_dir = dirname(find_in_parent_folders("cluster.hcl"))

  name = trimprefix(basename(get_terragrunt_dir()), "node-group-")
}

terraform {
  source = "${get_repo_root()}/modules//eks-node-group"
}

dependency "cluster" {
  config_path = "${local.cluster_dir}/cluster"

  mock_outputs = {
    cluster_name                       = "mock-cluster"
    cluster_endpoint                   = "https://MOCK.gr7.ap-southeast-1.eks.amazonaws.com"
    cluster_certificate_authority_data = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCg=="
    cluster_service_cidr               = "172.20.0.0/16"
    node_security_group_id             = "sg-00000000000000003"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

dependency "vpc" {
  config_path = "${local.account_dir}/${local.region.aws_region}/vpc/vpc"

  mock_outputs = {
    private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002", "subnet-00000000000000003"]
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  name = local.name

  cluster_name                       = dependency.cluster.outputs.cluster_name
  cluster_endpoint                   = dependency.cluster.outputs.cluster_endpoint
  cluster_certificate_authority_data = dependency.cluster.outputs.cluster_certificate_authority_data
  cluster_service_cidr               = dependency.cluster.outputs.cluster_service_cidr
  node_security_group_id             = dependency.cluster.outputs.node_security_group_id
  subnet_ids                         = dependency.vpc.outputs.private_subnet_ids

  # Defaults - a unit overrides any of them.
  ami_type       = "AL2023_x86_64_STANDARD"
  instance_types = ["t3.large"]
  capacity_type  = "ON_DEMAND"
  min_size       = 1
  max_size       = 3
  desired_size   = 2
  disk_size      = 50
}
