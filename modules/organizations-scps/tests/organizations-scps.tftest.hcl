mock_provider "aws" {
  source = "../_mocks"
}

variables {
  policies = {
    deny-leave-organization = {
      description = "No account leaves the organisation"
      content     = "{\"Version\": \"2012-10-17\", \"Statement\": [{\"Effect\": \"Deny\", \"Action\": \"organizations:LeaveOrganization\", \"Resource\": \"*\"}]}"
      target_ids  = ["r-exmp"]
    }
    region-allowlist = {
      description = "Two regions only"
      content     = "{\"Version\": \"2012-10-17\", \"Statement\": [{\"Effect\": \"Deny\", \"NotAction\": \"iam:*\", \"Resource\": \"*\"}]}"
      target_ids  = ["ou-exmp-33333333", "ou-exmp-44444444"]
    }
  }
}

run "attachments" {
  command = plan

  assert {
    condition     = length(aws_organizations_policy_attachment.this) == 3
    error_message = "one attachment per policy target"
  }
  assert {
    condition     = aws_organizations_policy.this["deny-leave-organization"].content == jsonencode(jsondecode(var.policies["deny-leave-organization"].content))
    error_message = "content is uploaded minified"
  }
}

run "invalid_json_refused" {
  command = plan

  variables {
    policies = { broken = { description = "x", content = "{not json", target_ids = ["r-exmp"] } }
  }

  expect_failures = [var.policies]
}
