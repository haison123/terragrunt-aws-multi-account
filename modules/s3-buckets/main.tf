# A collection of S3 buckets (terraform-aws-modules/s3-bucket), one map entry
# each, with the guardrails of this organisation built in:
#   - every public access block on, ACLs disabled (BucketOwnerEnforced)
#   - TLS-only (deny insecure transport, require TLS 1.2+)
#   - default encryption: SSE-KMS with kms_key_arn, else SSE-S3
#   - versioning on, noncurrent versions expire, incomplete uploads aborted

locals {
  d = var.defaults

  buckets = {
    for k, v in var.buckets : k => {
      versioning             = coalesce(v.versioning, local.d.versioning)
      kms_key_arn            = v.kms_key_arn != null ? v.kms_key_arn : local.d.kms_key_arn
      force_destroy          = coalesce(v.force_destroy, local.d.force_destroy)
      noncurrent_days        = v.noncurrent_days != null ? v.noncurrent_days : local.d.noncurrent_days
      expiration_days        = v.expiration_days != null ? v.expiration_days : local.d.expiration_days
      abort_multipart_days   = coalesce(v.abort_multipart_days, local.d.abort_multipart_days)
      intelligent_tiering_at = v.intelligent_tiering_at != null ? v.intelligent_tiering_at : local.d.intelligent_tiering_at
      tags                   = merge(var.tags, v.tags)
    }
  }
}

module "bucket" {
  source  = "terraform-aws-modules/s3-bucket/aws"
  version = "5.18.0"

  for_each = local.buckets

  bucket        = "${var.name_prefix}-${each.key}"
  force_destroy = each.value.force_destroy

  block_public_acls        = true
  block_public_policy      = true
  ignore_public_acls       = true
  restrict_public_buckets  = true
  control_object_ownership = true
  object_ownership         = "BucketOwnerEnforced"

  attach_deny_insecure_transport_policy = true
  attach_require_latest_tls_policy      = true

  versioning = {
    enabled = each.value.versioning
  }

  server_side_encryption_configuration = {
    rule = {
      bucket_key_enabled = each.value.kms_key_arn != null
      apply_server_side_encryption_by_default = {
        sse_algorithm     = each.value.kms_key_arn != null ? "aws:kms" : "AES256"
        kms_master_key_id = each.value.kms_key_arn
      }
    }
  }

  lifecycle_rule = [
    {
      id                                     = "default"
      enabled                                = true
      filter                                 = {}
      abort_incomplete_multipart_upload_days = each.value.abort_multipart_days
      expiration                             = each.value.expiration_days == null ? null : { days = each.value.expiration_days }
      noncurrent_version_expiration          = each.value.noncurrent_days == null ? null : { noncurrent_days = each.value.noncurrent_days }
      transition = each.value.intelligent_tiering_at == null ? [] : [
        { days = each.value.intelligent_tiering_at, storage_class = "INTELLIGENT_TIERING" }
      ]
    }
  ]

  tags = each.value.tags
}
