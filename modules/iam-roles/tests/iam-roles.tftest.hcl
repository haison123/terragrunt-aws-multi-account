mock_provider "aws" {
  source = "../_mocks"
}

variables {
  name_prefix = "test"
  roles = {
    ebs-csi-driver = {
      pod_identity        = true
      managed_policy_arns = { ebs = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy" }
    }
    batch = {
      trusted_services  = ["ec2.amazonaws.com"]
      trusted_role_arns = ["arn:aws:iam::222222222222:role/deployer"]
      inline_statements = [{ sid = "Read", actions = ["s3:GetObject"], resources = ["arn:aws:s3:::example/*"] }]
    }
  }
}

run "trust_from_intents" {
  command = plan

  assert {
    condition     = tolist(keys(local.roles["ebs-csi-driver"].trust)) == tolist(["eks_pod_identity"])
    error_message = "pod identity role: ${jsonencode(keys(local.roles["ebs-csi-driver"].trust))}"
  }
  assert {
    condition     = tolist(keys(local.roles["batch"].trust)) == tolist(["roles", "services"])
    error_message = "service + role trust: ${jsonencode(keys(local.roles["batch"].trust))}"
  }
  assert {
    condition     = tolist(keys(local.roles["batch"].inline)) == tolist(["Read"])
    error_message = "inline statements keyed by sid"
  }
}

run "trust_required" {
  command = plan

  variables {
    roles = { orphan = {} }
  }

  expect_failures = [var.roles]
}

run "star_on_star_refused" {
  command = plan

  variables {
    roles = {
      admin = {
        trusted_services  = ["ec2.amazonaws.com"]
        inline_statements = [{ actions = ["*"], resources = ["*"] }]
      }
    }
  }

  expect_failures = [var.roles]
}
