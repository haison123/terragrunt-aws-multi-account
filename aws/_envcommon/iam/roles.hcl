# L4 component: the IAM roles of a workload account (modules/iam-roles). IAM is
# region-less, so the unit sits in _global/ and reads the regional outputs it
# needs from the account's primary region (account.hcl primary_region).
locals {
  account     = read_terragrunt_config(find_in_parent_folders("account.hcl")).locals
  account_dir = dirname(find_in_parent_folders("account.hcl"))
}

terraform {
  source = "${get_repo_root()}/modules//iam-roles"
}

dependency "s3" {
  config_path = "${local.account_dir}/${local.account.primary_region}/s3/buckets"

  mock_outputs = {
    buckets = { assets = { arn = "arn:aws:s3:::mock-assets" } }
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate"]
}

inputs = {
  name_prefix = local.account.name_prefix

  roles = {
    # Pod Identity roles: the association to a service account is made per
    # cluster, by eks/<cluster>/addons (add-ons) or eks/<cluster>/pod-identity.

    # The EBS CSI driver add-on of the EKS clusters (eks/<cluster>/addons).
    ebs-csi-driver = {
      description  = "EBS CSI driver add-on (EKS Pod Identity)"
      pod_identity = true
      managed_policy_arns = {
        AmazonEBSCSIDriverPolicy = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
      }
    }

    # External Secrets Operator, service account external-secrets/external-secrets:
    # read the secrets of this workload (Secrets Manager, "<name_prefix>/..." names).
    external-secrets = {
      description  = "External Secrets Operator (EKS Pod Identity): read the workload's secrets"
      pod_identity = true
      inline_statements = [
        {
          sid       = "ReadWorkloadSecrets"
          actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
          resources = ["arn:aws:secretsmanager:${local.account.primary_region}:${local.account.account_id}:secret:${local.account.name_prefix}/*"]
        },
      ]
    }

    # The app backend, service account app/app-backend: its assets bucket only.
    app-backend = {
      description  = "App backend (EKS Pod Identity): read and write the assets bucket"
      pod_identity = true
      inline_statements = [
        {
          sid       = "AssetsObjects"
          actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
          resources = ["${dependency.s3.outputs.buckets["assets"].arn}/*"]
        },
        {
          sid       = "AssetsList"
          actions   = ["s3:ListBucket"]
          resources = [dependency.s3.outputs.buckets["assets"].arn]
        },
      ]
    }
  }
}
