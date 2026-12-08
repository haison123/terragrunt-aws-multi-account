# Service control policies of the organisation and their attachments. The
# document is minified before upload, so the 5,120-character limit applies to
# the content, not to its formatting in the repository.

locals {
  attachments = merge([
    for name, p in var.policies : {
      for target in p.target_ids : "${name}/${target}" => { policy = name, target = target }
    }
  ]...)
}

resource "aws_organizations_policy" "this" {
  for_each = var.policies

  name        = each.key
  description = each.value.description
  type        = "SERVICE_CONTROL_POLICY"
  content     = jsonencode(jsondecode(each.value.content))

  tags = var.tags
}

resource "aws_organizations_policy_attachment" "this" {
  for_each = local.attachments

  policy_id = aws_organizations_policy.this[each.value.policy].id
  target_id = each.value.target
}
