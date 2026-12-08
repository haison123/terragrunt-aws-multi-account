# terraform test (no AWS): names and trust conditions the rest of the repo
# relies on - aws/root.hcl derives the bucket name, ci/aws_auth.py the roles.
mock_provider "aws" {
  source = "../modules/_mocks" # valid JSON for the policy documents
}

variables {
  account_name        = "aws-app-dev-01"
  account_id          = "111111111111"
  gitlab_project_path = "example-org/terragrunt-aws-multi-account"
}

run "names_match_root_hcl" {
  command = plan

  assert {
    condition     = aws_s3_bucket.state.bucket == "example-tfstate-aws-app-dev-01"
    error_message = "state bucket must be <state_bucket_prefix>-<account_name>, as aws/root.hcl derives it"
  }
  assert {
    condition     = aws_iam_role.plan.name == "terragrunt-plan" && aws_iam_role.apply.name == "terragrunt-apply"
    error_message = "role names must match common.hcl iac_roles"
  }
}

run "apply_role_needs_a_protected_environment" {
  command = plan

  assert {
    condition     = output.apply_role_sub == "project_path:example-org/terragrunt-aws-multi-account:ref_type:branch:ref:*:environment_protected:true:deployment_tier:production"
    error_message = "the apply role must only trust jobs deploying to a protected production environment"
  }
}

run "account_id_validated" {
  command = plan

  variables {
    account_id = "1234"
  }
  expect_failures = [var.account_id]
}
