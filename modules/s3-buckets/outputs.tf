output "buckets" {
  description = "Per bucket key: id (name), arn, regional_domain_name."
  value = {
    for k, m in module.bucket : k => {
      id                   = m.s3_bucket_id
      arn                  = m.s3_bucket_arn
      regional_domain_name = m.s3_bucket_bucket_regional_domain_name
    }
  }
}
