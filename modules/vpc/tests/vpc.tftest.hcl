# Plan-only tests with a mocked AWS provider: no account, no credentials.
mock_provider "aws" {
  source = "../_mocks"
}

variables {
  name = "test-vpc"
  cidr = "10.10.0.0/16"
  azs  = ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"]
}

run "computed_subnet_plan" {
  command = plan

  assert {
    condition     = tolist(local.private_subnets) == tolist(["10.10.0.0/19", "10.10.32.0/19", "10.10.64.0/19"])
    error_message = "private subnets: ${jsonencode(local.private_subnets)}"
  }
  assert {
    condition     = tolist(local.public_subnets) == tolist(["10.10.96.0/22", "10.10.100.0/22", "10.10.104.0/22"])
    error_message = "public subnets: ${jsonencode(local.public_subnets)}"
  }
  assert {
    condition     = tolist(local.database_subnets) == tolist(["10.10.112.0/22", "10.10.116.0/22", "10.10.120.0/22"])
    error_message = "database subnets: ${jsonencode(local.database_subnets)}"
  }
}

run "explicit_subnets_win" {
  command = plan

  variables {
    azs             = ["ap-southeast-1a", "ap-southeast-1b"]
    private_subnets = ["10.10.0.0/20", "10.10.16.0/20"]
  }

  assert {
    condition     = tolist(local.private_subnets) == tolist(["10.10.0.0/20", "10.10.16.0/20"]) && length(local.public_subnets) == 2
    error_message = "explicit private subnets must be kept, the other tiers computed for 2 AZs"
  }
}

run "four_azs_refused" {
  command = plan

  variables {
    azs = ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c", "ap-southeast-1d"]
  }

  expect_failures = [var.azs]
}
