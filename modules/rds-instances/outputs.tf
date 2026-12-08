output "instances" {
  description = "Per DB key: identifier, arn, address, endpoint, port, resource_id and the Secrets Manager secret of the master password."
  value = {
    for k, m in module.db : k => {
      identifier             = m.db_instance_identifier
      arn                    = m.db_instance_arn
      address                = m.db_instance_address
      endpoint               = m.db_instance_endpoint
      port                   = m.db_instance_port
      resource_id            = m.db_instance_resource_id
      master_user_secret_arn = m.db_instance_master_user_secret_arn
    }
  }
}
