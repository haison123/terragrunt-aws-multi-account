output "node_group_name" {
  description = "Name of the node group."
  value       = var.name
}

output "kubernetes_version" {
  description = "Kubernetes version of the nodes (from the name)."
  value       = local.kubernetes_version
}

output "node_group_arn" {
  description = "ARN of the node group."
  value       = module.node_group.node_group_arn
}

output "node_group_autoscaling_group_names" {
  description = "Auto Scaling groups behind the node group."
  value       = module.node_group.node_group_autoscaling_group_names
}

output "iam_role_arn" {
  description = "Node role of the group."
  value       = module.node_group.iam_role_arn
}

output "launch_template_id" {
  description = "Launch template of the group."
  value       = module.node_group.launch_template_id
}
