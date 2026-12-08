output "security_group_ids" {
  description = "Security group id per key."
  value       = { for k, m in module.sg : k => m.id }
}

output "security_groups" {
  description = "Per key: id, arn, name."
  value       = { for k, m in module.sg : k => { id = m.id, arn = m.arn, name = m.name } }
}
