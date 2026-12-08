mock_provider "aws" {
  source = "../_mocks"
}

variables {
  name_prefix            = "test"
  subnet_ids             = ["subnet-aaaa", "subnet-bbbb"]
  vpc_security_group_ids = ["sg-1111"]
  instances = {
    bastion = {}
    worker = {
      subnet_index      = 1
      instance_type     = "t3.small"
      iam_role_policies = { s3 = "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess" }
    }
  }
}

run "defaults_and_overrides" {
  command = plan

  assert {
    condition     = local.instances["bastion"].instance_type == "t3.micro" && local.instances["bastion"].subnet_id == "subnet-aaaa"
    error_message = "bastion takes the defaults and the first subnet"
  }
  assert {
    condition     = local.instances["worker"].subnet_id == "subnet-bbbb" && local.instances["worker"].instance_type == "t3.small"
    error_message = "worker overrides type and subnet"
  }
  assert {
    condition     = length(local.instances["worker"].iam_role_policies) == 2
    error_message = "the SSM core policy is always kept next to the instance's own"
  }
}

run "subnet_required" {
  command = plan

  variables {
    subnet_ids = []
    instances  = { lonely = {} }
  }

  expect_failures = [var.instances]
}
