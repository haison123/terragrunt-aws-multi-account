# One file per account: cp example.tfvars accounts/aws-app-dev-01.tfvars
account_name        = "aws-app-dev-01"
account_id          = "111111111111"
region              = "ap-southeast-1"
gitlab_project_path = "example-org/terragrunt-aws-multi-account"

# SSO permission sets of the platform team (role names carry a random suffix).
human_plan_principal_arns = [
  "arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/*/AWSReservedSSO_PlatformReadOnly_*",
  "arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/*/AWSReservedSSO_PlatformAdmin_*",
]
human_apply_principal_arns = [
  "arn:aws:iam::111111111111:role/aws-reserved/sso.amazonaws.com/*/AWSReservedSSO_PlatformAdmin_*",
]
