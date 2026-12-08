output "state_bucket" {
  description = "The account's state bucket (aws/root.hcl derives the same name)."
  value       = aws_s3_bucket.state.bucket
}

output "plan_role_arn" {
  description = "Role of MR plans, drift checks and people (ci/aws_auth.py, TG_IAC_ROLE=plan)."
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Role of the protected apply job (TG_IAC_ROLE=apply)."
  value       = aws_iam_role.apply.arn
}

output "oidc_provider_arn" {
  description = "The GitLab OIDC provider of this account."
  value       = aws_iam_openid_connect_provider.gitlab.arn
}

output "apply_role_sub" {
  description = "The sub claim the apply role accepts - compare with a decoded ID token of the apply job."
  value       = local.sub_protected_env
}
