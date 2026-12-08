output "role_arns" {
  description = "Role ARN per key."
  value       = { for k, m in module.role : k => m.arn }
}

output "roles" {
  description = "Per key: name, arn."
  value       = { for k, m in module.role : k => { name = m.name, arn = m.arn } }
}
