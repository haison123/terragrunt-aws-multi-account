# L4 component: who may use the Kubernetes API of a cluster, besides its
# admins (modules/eks-access-entries). Unit: <account>/<region>/eks/<cluster>/access-entries.
# Cluster admins (account.hcl cluster_admin_role_name) are granted with the
# cluster itself, so a cluster is never without one.
#
# The entries below are what every environment grants. A unit widens them
# with `merge_strategy = "deep"` on its envcommon include: its inputs are then
# merged key by key into these (aws-app-dev-01: developers may also edit the
# app namespace).
locals {
  account     = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  region      = read_terragrunt_config(find_in_parent_folders("region.hcl")).locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))
  cluster_dir = dirname(find_in_parent_folders("cluster.hcl"))
}

terraform {
  source = "${get_repo_root()}/modules//eks-access-entries"
}

dependency "cluster" {
  config_path = "${local.cluster_dir}/cluster"

  mock_outputs = {
    cluster_name = "mock-cluster"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

dependency "ec2" {
  config_path = "${local.account_dir}/${local.region.aws_region}/ec2/instances"

  mock_outputs = {
    instances = {
      bastion = { iam_role_arn = "arn:aws:iam::000000000000:role/mock-bastion" }
    }
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  cluster_name = dependency.cluster.outputs.cluster_name

  access_entries = {
    # The SSM bastion of the account (ec2/instances): kubectl to the private
    # API endpoint from inside the VPC. Read-only: changes go through Git.
    bastion = {
      principal_arn = dependency.ec2.outputs.instances["bastion"].iam_role_arn
      policies = {
        view = { policy = "AmazonEKSViewPolicy" }
      }
    }

    # Developers (SSO permission set / federated role, account.hcl): read
    # the whole cluster.
    developers = {
      principal_arn = "arn:aws:iam::${local.account.account_id}:role/${local.account.cluster_developer_role_name}"
      policies = {
        view = { policy = "AmazonEKSViewPolicy" }
      }
    }
  }
}
