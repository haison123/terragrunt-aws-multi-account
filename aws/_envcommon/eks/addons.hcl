# L4 component: the EKS add-ons that run on nodes (modules/eks-addons).
# Unit: <account>/<region>/eks/<cluster>/addons. Builds from versions.hcl, by
# the cluster's Kubernetes version.
#
# Applied after every node group of the cluster (the dependencies block is
# built from the node-group-* folders next to this unit): coredns, the EBS CSI
# controller and metrics-server are Deployments, and an add-on whose pods
# cannot be scheduled stays DEGRADED until the apply times out.
locals {
  cluster     = read_terragrunt_config(find_in_parent_folders("cluster.hcl")).locals
  versions    = read_terragrunt_config("${dirname(find_in_parent_folders("root.hcl"))}/_envcommon/eks/versions.hcl").locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))
  cluster_dir = dirname(find_in_parent_folders("cluster.hcl"))

  addon_versions = local.versions.addons[local.cluster.kubernetes_version]
}

terraform {
  source = "${get_repo_root()}/modules//eks-addons"
}

dependencies {
  paths = [for f in fileset(local.cluster_dir, "node-group-*/terragrunt.hcl") : "${local.cluster_dir}/${dirname(f)}"]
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
      ebs-csi-driver = "arn:aws:iam::000000000000:role/mock-ebs-csi-driver"
    }
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  cluster_name = dependency.cluster.outputs.cluster_name

  addons = {
    coredns = {
      addon_version = local.addon_versions["coredns"]
    }

    # EBS volumes for PersistentVolumeClaims. IAM through Pod Identity: the
    # add-on owns the association of its controller's service account.
    aws-ebs-csi-driver = {
      addon_version         = local.addon_versions["aws-ebs-csi-driver"]
      pod_identity_role_arn = dependency.iam.outputs.role_arns["ebs-csi-driver"]
      service_account       = "ebs-csi-controller-sa"
    }

    # metrics.k8s.io: kubectl top and the HorizontalPodAutoscaler.
    metrics-server = {
      addon_version = local.addon_versions["metrics-server"]
    }
  }
}
