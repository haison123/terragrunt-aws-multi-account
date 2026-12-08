# Shared mock values for `terraform test` (mock_provider "aws" { source = "../_mocks" }).
# A mocked provider returns random strings for computed attributes; the
# upstream modules feed some of them to fields AWS validates (JSON policies,
# ARNs), so those get realistic values here.

mock_data "aws_partition" {
  defaults = {
    partition  = "aws"
    dns_suffix = "amazonaws.com"
  }
}

mock_data "aws_caller_identity" {
  defaults = {
    account_id = "111111111111"
    arn        = "arn:aws:iam::111111111111:role/terragrunt-apply"
    user_id    = "AROAEXAMPLE:terragrunt"
  }
}

mock_data "aws_iam_session_context" {
  defaults = {
    issuer_arn = "arn:aws:iam::111111111111:role/terragrunt-apply"
  }
}

mock_data "aws_iam_policy_document" {
  defaults = {
    json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
  }
}

mock_data "aws_region" {
  defaults = {
    name   = "ap-southeast-1"
    region = "ap-southeast-1"
  }
}
