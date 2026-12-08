# L4 component: the EKS Pod Identity associations of a cluster
# (modules/eks-pod-identity). Unit: <account>/<region>/eks/<cluster>/pod-identity.
#
# A workload gets AWS access in two steps, in two units:
#   1. its role, in _global/iam/roles (`pod_identity = true`: trust
#      pods.eks.amazonaws.com) - what it may do
#   2. the association below - which service account, on which cluster, gets it
# The same workload runs in every environment, so the associations are the
# same everywhere; the roles' rights follow each account (bucket, secrets).
locals {
  account_dir = dirname(find_in_parent_folders("account.hcl"))
  cluster_dir = dirname(find_in_parent_folders("cluster.hcl"))
}

terraform {
  source = "${get_repo_root()}/modules//eks-pod-identity"
}

dependency "cluster" {
  config_path = "${local.cluster_dir}/cluster"

  mock_outputs = {
    cluster_name = "mock-cluster"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

dependency "iam" {
  config_path = "${local.account_dir}/_global/iam/roles"

  mock_outputs = {
    role_arns = {
      external-secrets = "arn:aws:iam::000000000000:role/mock-external-secrets"
      app-backend      = "arn:aws:iam::000000000000:role/mock-app-backend"
    }
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  cluster_name = dependency.cluster.outputs.cluster_name

  associations = {
    # Cluster services
    external-secrets = {
      namespace       = "external-secrets"
      service_account = "external-secrets"
      role_arn        = dependency.iam.outputs.role_arns["external-secrets"]
      tags            = { App = "external-secrets" }
    }

    # Applications
    app-backend = {
      namespace       = "app"
      service_account = "app-backend"
      role_arn        = dependency.iam.outputs.role_arns["app-backend"]
      tags            = { App = "app-backend" }
    }
  }
}
