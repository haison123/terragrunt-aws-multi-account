output "policies" {
  description = "Per policy name: id and arn."
  value       = { for k, p in aws_organizations_policy.this : k => { id = p.id, arn = p.arn } }
}

output "attachments" {
  description = "Attachments as <policy>/<target id>."
  value       = keys(aws_organizations_policy_attachment.this)
}
