output "addons" {
  description = "Per add-on: version and ARN."
  value = {
    for k, a in aws_eks_addon.this : k => {
      addon_version = a.addon_version
      arn           = a.arn
    }
  }
}
