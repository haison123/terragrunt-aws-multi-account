output "instances" {
  description = "Per instance key: id, arn, private_ip, availability_zone, iam_role_name, iam_role_arn."
  value = {
    for k, m in module.instance : k => {
      id                = m.id
      arn               = m.arn
      private_ip        = m.private_ip
      availability_zone = m.availability_zone
      iam_role_name     = m.iam_role_name
      iam_role_arn      = m.iam_role_arn
    }
  }
}

output "ids" {
  description = "Instance id per key."
  value       = { for k, m in module.instance : k => m.id }
}
