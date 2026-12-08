mock_provider "aws" {
  source = "../_mocks"
}

variables {
  name_prefix = "example-test"
  buckets = {
    assets  = {}
    backups = { noncurrent_days = 30, intelligent_tiering_at = 30, kms_key_arn = "arn:aws:kms:ap-southeast-1:111111111111:key/example" }
  }
}

run "buckets" {
  command = plan

  assert {
    condition     = local.buckets["assets"].versioning && local.buckets["assets"].noncurrent_days == 90
    error_message = "defaults apply"
  }
  assert {
    condition     = local.buckets["backups"].intelligent_tiering_at == 30 && local.buckets["backups"].kms_key_arn != null
    error_message = "overrides apply"
  }
}

run "invalid_key_refused" {
  command = plan

  variables {
    buckets = { "Bad_Key" = {} }
  }

  expect_failures = [var.buckets]
}
