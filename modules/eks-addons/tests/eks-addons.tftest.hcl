mock_provider "aws" {
  source = "../_mocks"
}

variables {
  cluster_name = "test"
  addons = {
    coredns = { addon_version = "v1.14.7-eksbuild.11" }
    aws-ebs-csi-driver = {
      addon_version         = "v1.67.0-eksbuild.1"
      pod_identity_role_arn = "arn:aws:iam::111111111111:role/test-ebs-csi-driver"
      service_account       = "ebs-csi-controller-sa"
    }
  }
}

run "addons" {
  command = plan

  assert {
    condition     = length(aws_eks_addon.this["coredns"].pod_identity_association) == 0
    error_message = "no association without a role"
  }
  assert {
    condition     = one(aws_eks_addon.this["aws-ebs-csi-driver"].pod_identity_association).service_account == "ebs-csi-controller-sa"
    error_message = "the add-on owns its Pod Identity association"
  }
  assert {
    condition     = alltrue([for k, a in aws_eks_addon.this : a.preserve && a.resolve_conflicts_on_create == "NONE"])
    error_message = "preserve on delete, never overwrite a self-managed install on create"
  }
}

run "role_without_service_account_refused" {
  command = plan

  variables {
    addons = {
      aws-ebs-csi-driver = {
        addon_version         = "v1.67.0-eksbuild.1"
        pod_identity_role_arn = "arn:aws:iam::111111111111:role/test-ebs-csi-driver"
      }
    }
  }

  expect_failures = [var.addons]
}

run "control_plane_addon_refused" {
  command = plan

  variables {
    addons = {
      vpc-cni = { addon_version = "v1.23.2-eksbuild.1" }
    }
  }

  expect_failures = [var.addons]
}
